from decimal import Decimal

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import String, func, or_, select
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import require_client
from app.models.models import Account, ClientSupportTicket, SecurityEvent, Transaction, User
from app.routers.auth import _hash_password, _verify_password
from app.services.aegis_pipeline import evaluate_flow, map_severity

router = APIRouter(prefix="/client", tags=["client"], dependencies=[Depends(require_client)])


class TransferCreate(BaseModel):
    sender_account_id: int = Field(gt=0)
    receiver_account_id: int = Field(gt=0)
    amount: Decimal = Field(gt=0, max_digits=14, decimal_places=2)
    note: str = Field(default="", max_length=160)


class ProfileUpdate(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)


class PasswordUpdate(BaseModel):
    current_password: str
    new_password: str = Field(min_length=8, max_length=128)


class SupportCreate(BaseModel):
    title: str = Field(min_length=3, max_length=160)
    message: str = Field(min_length=5, max_length=1000)


def _account(account: Account) -> dict:
    return {"id": account.id, "account_number": f"BS-{account.id:06d}", "balance": str(account.balance)}


def _transaction_json(row: Transaction, account_ids: set[int]) -> dict:
    outgoing = row.sender_account_id in account_ids
    return {
        "id": row.id,
        "direction": "OUTGOING" if outgoing else "INCOMING",
        "sender_account_id": row.sender_account_id,
        "receiver_account_id": row.receiver_account_id,
        "counterparty_account_id": row.receiver_account_id if outgoing else row.sender_account_id,
        "amount": str(row.amount),
        "note": row.note,
        "status": row.status,
        "created_at": row.created_at.isoformat(),
    }


def _owned_accounts(db: Session, user_id: int) -> list[Account]:
    return db.scalars(select(Account).where(Account.user_id == user_id).order_by(Account.id)).all()


def _transactions(db: Session, account_ids: set[int], limit: int) -> list[dict]:
    if not account_ids:
        return []
    rows = db.scalars(
        select(Transaction)
        .where(or_(Transaction.sender_account_id.in_(account_ids), Transaction.receiver_account_id.in_(account_ids)))
        .order_by(Transaction.created_at.desc())
        .limit(limit)
    ).all()
    return [_transaction_json(row, account_ids) for row in rows]


@router.get("/overview")
def overview(user: User = Depends(require_client), db: Session = Depends(get_db)):
    accounts = _owned_accounts(db, user.id)
    account_ids = {a.id for a in accounts}
    history = _transactions(db, account_ids, 8)
    pending = db.scalar(
        select(func.count()).select_from(Transaction).where(
            Transaction.status == "PENDING",
            or_(Transaction.sender_account_id.in_(account_ids), Transaction.receiver_account_id.in_(account_ids)),
        )
    ) if account_ids else 0
    return {
        "profile": {"id": user.id, "full_name": user.full_name, "email": user.email},
        "accounts": [_account(account) for account in accounts],
        "total_balance": str(sum((Decimal(str(a.balance)) for a in accounts), Decimal("0"))),
        "pending_transfers": pending or 0,
        "recent_transactions": history,
    }


@router.get("/accounts")
def accounts(user: User = Depends(require_client), db: Session = Depends(get_db)):
    return [_account(account) for account in _owned_accounts(db, user.id)]


@router.get("/transactions")
def transactions(limit: int = Query(100, ge=1, le=500), user: User = Depends(require_client), db: Session = Depends(get_db)):
    return _transactions(db, {a.id for a in _owned_accounts(db, user.id)}, limit)


@router.get("/beneficiaries")
def beneficiaries(search: str | None = None, limit: int = Query(100, ge=1, le=200), user: User = Depends(require_client), db: Session = Depends(get_db)):
    query = select(Account, User).join(User, User.id == Account.user_id).where(User.role == "CLIENT", User.id != user.id).order_by(User.full_name).limit(limit)
    if search:
        pattern = f"%{search.strip()}%"
        query = select(Account, User).join(User, User.id == Account.user_id).where(
            User.role == "CLIENT", User.id != user.id,
            or_(User.full_name.ilike(pattern), Account.id.cast(String).ilike(pattern)),
        ).order_by(User.full_name).limit(limit)
    rows = db.execute(query).all()
    return [{"account_id": a.id, "account_number": f"BS-{a.id:06d}", "full_name": u.full_name} for a, u in rows]


@router.post("/transfers", status_code=201)
def create_transfer(payload: TransferCreate, user: User = Depends(require_client), db: Session = Depends(get_db)):
    if payload.sender_account_id == payload.receiver_account_id:
        raise HTTPException(status_code=422, detail="Choisissez un autre compte bénéficiaire.")
    sender = db.get(Account, payload.sender_account_id)
    receiver = db.get(Account, payload.receiver_account_id)
    if sender is None or sender.user_id != user.id:
        raise HTTPException(status_code=404, detail="Votre compte source est introuvable.")
    if receiver is None:
        raise HTTPException(status_code=404, detail="Compte bénéficiaire introuvable.")
    if Decimal(str(sender.balance)) < payload.amount:
        raise HTTPException(status_code=409, detail="Solde insuffisant pour ce virement.")
    row = Transaction(sender_account_id=sender.id, receiver_account_id=receiver.id,
                      amount=payload.amount, note=payload.note.strip(), status="PENDING")
    db.add(row)
    verdict = evaluate_flow(
        text=payload.note.strip(),
        channel="transfer_note",
        tx_type="TRANSFER",
        tx_amount=float(payload.amount),
        human_decision="PENDING",
        record_audit=False,
    )
    severity = map_severity(verdict.get("alert_level"))
    summary = verdict.get("soc_summary") or ""
    db.add(SecurityEvent(
        event_type="CLIENT_TRANSFER_REQUESTED",
        severity=severity,
        description=(
            f"Demande de virement de {payload.amount} du compte {sender.id} au compte {receiver.id} "
            f"[{verdict.get('alert_level', 'NORMAL')}]. {summary}"
        )[:500],
    ))
    db.commit()
    db.refresh(row)
    return _transaction_json(row, {sender.id})


@router.patch("/profile")
def update_profile(payload: ProfileUpdate, user: User = Depends(require_client), db: Session = Depends(get_db)):
    user.full_name = payload.full_name.strip()
    db.commit()
    return {"id": user.id, "full_name": user.full_name, "email": user.email}


@router.put("/password")
def update_password(payload: PasswordUpdate, user: User = Depends(require_client), db: Session = Depends(get_db)):
    if not _verify_password(payload.current_password, user.password_hash):
        raise HTTPException(status_code=400, detail="Mot de passe actuel incorrect.")
    user.password_hash = _hash_password(payload.new_password)
    db.add(SecurityEvent(event_type="CLIENT_PASSWORD_CHANGED", severity="LOW", description=f"Mot de passe modifié pour le client {user.id}."))
    db.commit()
    return {"message": "Mot de passe modifié."}


@router.get("/support")
def support_requests(user: User = Depends(require_client), db: Session = Depends(get_db)):
    rows = db.scalars(select(ClientSupportTicket).where(ClientSupportTicket.client_id == user.id).order_by(ClientSupportTicket.created_at.desc())).all()
    return [{"id": r.id, "title": r.title, "message": r.message, "status": r.status, "created_at": r.created_at.isoformat()} for r in rows]


@router.post("/support", status_code=201)
def create_support_request(payload: SupportCreate, user: User = Depends(require_client), db: Session = Depends(get_db)):
    ticket = ClientSupportTicket(client_id=user.id, title=payload.title.strip(), message=payload.message.strip())
    db.add(ticket)
    support_verdict = evaluate_flow(
        text=f"{ticket.title} {ticket.message}",
        channel="support_ticket",
        tx_type=None,
        tx_amount=None,
        human_decision="PENDING",
        record_audit=False,
    )
    support_sev = map_severity(support_verdict.get("alert_level"))
    db.add(SecurityEvent(
        event_type="CLIENT_SUPPORT_REQUEST",
        severity=support_sev,
        description=(
            f"Demande d'assistance #{user.id} [{support_verdict.get('alert_level', 'NORMAL')}]: {ticket.title}"
        )[:500],
    ))
    db.commit()
    db.refresh(ticket)
    return {"id": ticket.id, "title": ticket.title, "message": ticket.message, "status": ticket.status, "created_at": ticket.created_at.isoformat()}
