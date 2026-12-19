from pathlib import Path
import hashlib
import secrets
from datetime import datetime, timezone
from decimal import Decimal

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import require_agent
from app.services.aegis_pipeline import evaluate_flow
from app.models.models import Account, AgentOperation, AgentRequest, ClientSupportTicket, SecurityEvent, Transaction, User

router = APIRouter(prefix="/agent", tags=["agent"], dependencies=[Depends(require_agent)])


class ClientCreate(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    email: str = Field(min_length=5, max_length=160)
    password: str = Field(min_length=10, max_length=128)
    opening_balance: Decimal = Field(default=Decimal("0.00"), ge=0, le=Decimal("100000000"))


class OperationCreate(BaseModel):
    account_id: int = Field(gt=0)
    operation_type: str
    amount: Decimal = Field(gt=0, le=Decimal("100000000"), max_digits=14, decimal_places=2)
    note: str = Field(default="", max_length=300)


class TransferCreate(BaseModel):
    sender_account_id: int = Field(gt=0)
    receiver_account_id: int = Field(gt=0)
    amount: Decimal = Field(gt=0, le=Decimal("100000000"), max_digits=14, decimal_places=2)


class RequestCreate(BaseModel):
    client_id: int = Field(gt=0)
    title: str = Field(min_length=3, max_length=200)


class RequestUpdate(BaseModel):
    status: str


def _account_json(account: Account, user: User) -> dict:
    return {"id": account.id, "account_number": f"BS-{account.id:06d}", "balance": str(account.balance)}


def _client_json(user: User, account: Account | None) -> dict:
    return {
        "id": user.id, "full_name": user.full_name, "email": user.email,
        "role": user.role, "account": _account_json(account, user) if account else None,
    }


def _operation_json(op: AgentOperation) -> dict:
    return {"id": op.id, "account_id": op.account_id, "agent_id": op.agent_id,
            "operation_type": op.operation_type, "amount": str(op.amount),
            "status": op.status, "note": op.note, "created_at": op.created_at.isoformat()}


def _transfer_json(t: Transaction) -> dict:
    return {"id": t.id, "sender_account_id": t.sender_account_id,
            "receiver_account_id": t.receiver_account_id, "amount": str(t.amount),
            "status": t.status, "created_at": t.created_at.isoformat()}


def _audit(db: Session, event_type: str, description: str) -> None:
    db.add(SecurityEvent(event_type=event_type, severity="LOW", description=description))


@router.get("/dashboard")
def dashboard(db: Session = Depends(get_db)):
    today = datetime.now(timezone.utc).date()
    return {
        "total_clients": db.scalar(select(func.count()).select_from(User).where(User.role == "CLIENT")) or 0,
        "total_accounts": db.scalar(select(func.count()).select_from(Account)) or 0,
        "operations_today": db.scalar(select(func.count()).select_from(AgentOperation).where(func.date(AgentOperation.created_at) == today.isoformat())) or 0,
        "pending_operations": (db.scalar(select(func.count()).select_from(AgentOperation).where(AgentOperation.status == "PENDING")) or 0)
            + (db.scalar(select(func.count()).select_from(Transaction).where(Transaction.status == "PENDING")) or 0),
        "open_requests": db.scalar(select(func.count()).select_from(AgentRequest).where(AgentRequest.status.in_(["NEW", "IN_PROGRESS"]))) or 0,
        "open_support_tickets": db.scalar(select(func.count()).select_from(ClientSupportTicket).where(ClientSupportTicket.status.in_(["OPEN", "IN_PROGRESS"]))) or 0,
    }


@router.get("/clients")
def clients(search: str | None = None, limit: int = Query(100, ge=1, le=500), db: Session = Depends(get_db)):
    query = select(User).where(User.role == "CLIENT").order_by(User.full_name).limit(limit)
    if search:
        pattern = f"%{search.strip()}%"
        query = select(User).where(User.role == "CLIENT", or_(User.full_name.ilike(pattern), User.email.ilike(pattern))).order_by(User.full_name).limit(limit)
    users = db.scalars(query).all()
    ids = [u.id for u in users]
    accounts = db.scalars(select(Account).where(Account.user_id.in_(ids))).all() if ids else []
    by_user = {a.user_id: a for a in accounts}
    return [_client_json(u, by_user.get(u.id)) for u in users]


@router.post("/clients", status_code=status.HTTP_201_CREATED)
def create_client(payload: ClientCreate, db: Session = Depends(get_db)):
    email = str(payload.email).strip().lower()
    if "@" not in email or "." not in email.rsplit("@", 1)[-1]:
        raise HTTPException(status_code=422, detail="Adresse e-mail invalide.")
    if db.scalar(select(User).where(User.email == email)):
        raise HTTPException(status_code=409, detail="Cette adresse e-mail est déjà utilisée.")
    salt = secrets.token_hex(8)
    digest = hashlib.pbkdf2_hmac("sha256", payload.password.encode(), salt.encode(), 100_000).hex()
    user = User(full_name=payload.full_name.strip(), email=email, password_hash=f"{salt}${digest}", role="CLIENT")
    db.add(user)
    db.flush()
    account = Account(user_id=user.id, balance=payload.opening_balance)
    db.add(account)
    _audit(db, "AGENT_CLIENT_CREATED", f"Création du dossier client {user.id} ({email}) depuis l’espace agent.")
    db.commit()
    db.refresh(user)
    db.refresh(account)
    return _client_json(user, account)


@router.get("/operations")
def operations(limit: int = Query(100, ge=1, le=500), db: Session = Depends(get_db)):
    deposits = db.scalars(select(AgentOperation).order_by(AgentOperation.created_at.desc()).limit(limit)).all()
    transfers = db.scalars(select(Transaction).order_by(Transaction.created_at.desc()).limit(limit)).all()
    rows = [{"kind": "CASH", **_operation_json(row)} for row in deposits] + [{"kind": "TRANSFER", **_transfer_json(row)} for row in transfers]
    rows.sort(key=lambda row: row["created_at"], reverse=True)
    return rows[:limit]


@router.post("/operations", status_code=status.HTTP_201_CREATED)
def create_operation(payload: OperationCreate, agent: User = Depends(require_agent), db: Session = Depends(get_db)):
    kind = payload.operation_type.upper()
    if kind not in {"DEPOSIT", "WITHDRAWAL"}:
        raise HTTPException(status_code=422, detail="operation_type doit être DEPOSIT ou WITHDRAWAL.")
    account = db.get(Account, payload.account_id)
    if not account:
        raise HTTPException(status_code=404, detail="Compte introuvable.")
    if kind == "WITHDRAWAL" and Decimal(str(account.balance)) < payload.amount:
        raise HTTPException(status_code=409, detail="Solde insuffisant pour ce retrait.")
    row = AgentOperation(account_id=account.id, agent_id=agent.id, operation_type=kind,
                         amount=payload.amount, note=payload.note.strip())
    db.add(row)
    _audit(db, "AGENT_OPERATION_CREATED", f"Opération {kind} de {payload.amount} sur le compte {account.id}, en attente de validation.")
    db.commit()
    db.refresh(row)
    return _operation_json(row)


@router.post("/transfers", status_code=status.HTTP_201_CREATED)
def create_transfer(payload: TransferCreate, db: Session = Depends(get_db)):
    if payload.sender_account_id == payload.receiver_account_id:
        raise HTTPException(status_code=422, detail="Les comptes émetteur et bénéficiaire doivent être différents.")
    sender, receiver = db.get(Account, payload.sender_account_id), db.get(Account, payload.receiver_account_id)
    if not sender or not receiver:
        raise HTTPException(status_code=404, detail="Compte émetteur ou bénéficiaire introuvable.")
    if Decimal(str(sender.balance)) < payload.amount:
        raise HTTPException(status_code=409, detail="Solde insuffisant pour ce virement.")
    transfer = Transaction(sender_account_id=sender.id, receiver_account_id=receiver.id, amount=payload.amount, status="PENDING")
    db.add(transfer)
    _audit(db, "AGENT_TRANSFER_CREATED", f"Virement {payload.amount} du compte {sender.id} au compte {receiver.id}, en attente de validation.")
    db.commit()
    db.refresh(transfer)
    return _transfer_json(transfer)


@router.post("/operations/{operation_id}/review")
def review_operation(operation_id: int, decision: str = Query(..., pattern="^(approve|reject)$"), db: Session = Depends(get_db)):
    row = db.get(AgentOperation, operation_id)
    if not row:
        raise HTTPException(status_code=404, detail="Opération introuvable.")
    if row.status != "PENDING":
        raise HTTPException(status_code=409, detail="Cette opération a déjà été traitée.")
    account = db.get(Account, row.account_id)
    if decision == "approve":
        balance = Decimal(str(account.balance))
        if row.operation_type == "WITHDRAWAL" and balance < Decimal(str(row.amount)):
            raise HTTPException(status_code=409, detail="Solde devenu insuffisant.")
        account.balance = balance + Decimal(str(row.amount)) * (1 if row.operation_type == "DEPOSIT" else -1)
        row.status = "COMPLETED"
    else:
        row.status = "REJECTED"
    _audit(db, "AGENT_OPERATION_REVIEWED", f"Opération {row.id} passée au statut {row.status}.")
    db.commit()
    db.refresh(row)
    return _operation_json(row)


@router.post("/transfers/{transfer_id}/review")
def review_transfer(transfer_id: int, decision: str = Query(..., pattern="^(approve|reject)$"), db: Session = Depends(get_db)):
    row = db.get(Transaction, transfer_id)
    if not row:
        raise HTTPException(status_code=404, detail="Virement introuvable.")
    if row.status != "PENDING":
        raise HTTPException(status_code=409, detail="Ce virement a déjà été traité.")
    if decision == "approve":
        sender, receiver = db.get(Account, row.sender_account_id), db.get(Account, row.receiver_account_id)
        amount = Decimal(str(row.amount))
        if Decimal(str(sender.balance)) < amount:
            raise HTTPException(status_code=409, detail="Solde devenu insuffisant.")
        sender.balance = Decimal(str(sender.balance)) - amount
        receiver.balance = Decimal(str(receiver.balance)) + amount
        row.status = "COMPLETED"
    else:
        row.status = "BLOCKED"
    _audit(db, "AGENT_TRANSFER_REVIEWED", f"Virement {row.id} passé au statut {row.status}.")
    db.commit()
    db.refresh(row)
    return _transfer_json(row)


@router.get("/requests")
def requests(limit: int = Query(100, ge=1, le=500), db: Session = Depends(get_db)):
    rows = db.scalars(select(AgentRequest).order_by(AgentRequest.created_at.desc()).limit(limit)).all()
    return [{"id": r.id, "client_id": r.client_id, "title": r.title, "status": r.status, "created_at": r.created_at.isoformat()} for r in rows]


@router.post("/requests", status_code=status.HTTP_201_CREATED)
def create_request(payload: RequestCreate, agent: User = Depends(require_agent), db: Session = Depends(get_db)):
    client = db.get(User, payload.client_id)
    if not client or client.role != "CLIENT":
        raise HTTPException(status_code=404, detail="Client introuvable.")
    row = AgentRequest(client_id=client.id, agent_id=agent.id, title=payload.title.strip())
    db.add(row)
    _audit(db, "AGENT_REQUEST_CREATED", f"Création d’une demande pour le client {client.id}.")
    db.commit()
    db.refresh(row)
    return {"id": row.id, "client_id": row.client_id, "title": row.title, "status": row.status, "created_at": row.created_at.isoformat()}


@router.patch("/requests/{request_id}")
def update_request(request_id: int, payload: RequestUpdate, db: Session = Depends(get_db)):
    if payload.status not in {"NEW", "IN_PROGRESS", "RESOLVED"}:
        raise HTTPException(status_code=422, detail="Statut invalide.")
    row = db.get(AgentRequest, request_id)
    if not row:
        raise HTTPException(status_code=404, detail="Demande introuvable.")
    row.status = payload.status
    _audit(db, "AGENT_REQUEST_UPDATED", f"Demande client {row.id} passée au statut {row.status}.")
    db.commit()
    db.refresh(row)
    return {"id": row.id, "client_id": row.client_id, "title": row.title, "status": row.status, "created_at": row.created_at.isoformat()}


@router.get("/support")
def support_tickets(limit: int = Query(100, ge=1, le=500), db: Session = Depends(get_db)):
    rows = db.scalars(select(ClientSupportTicket).order_by(ClientSupportTicket.created_at.desc()).limit(limit)).all()
    clients = {u.id: u.full_name for u in db.scalars(select(User).where(User.id.in_({r.client_id for r in rows}))).all()} if rows else {}
    return [{"id": r.id, "client_id": r.client_id, "client_name": clients.get(r.client_id, "Client"),
             "title": r.title, "message": r.message, "status": r.status,
             "created_at": r.created_at.isoformat()} for r in rows]


@router.patch("/support/{ticket_id}")
def update_support_ticket(ticket_id: int, payload: RequestUpdate, db: Session = Depends(get_db)):
    if payload.status not in {"OPEN", "IN_PROGRESS", "RESOLVED"}:
        raise HTTPException(status_code=422, detail="Statut invalide.")
    row = db.get(ClientSupportTicket, ticket_id)
    if not row:
        raise HTTPException(status_code=404, detail="Demande d’assistance introuvable.")
    row.status = payload.status
    db.commit()
    db.refresh(row)
    return {"id": row.id, "client_id": row.client_id, "title": row.title,
            "status": row.status, "created_at": row.created_at.isoformat()}


@router.get("/alerts")
def alerts(limit: int = Query(100, ge=1, le=500), db: Session = Depends(get_db)):
    events = db.scalars(select(SecurityEvent).where(SecurityEvent.severity.in_(["HIGH", "CRITICAL"])).order_by(SecurityEvent.created_at.desc()).limit(limit)).all()
    pending_ops = db.scalars(select(AgentOperation).where(AgentOperation.status == "PENDING").order_by(AgentOperation.created_at.desc()).limit(limit)).all()
    return ([{"id": f"event-{e.id}", "type": e.event_type, "severity": e.severity, "message": e.description, "created_at": e.created_at.isoformat()} for e in events]
            + [{"id": f"operation-{o.id}", "type": "PENDING_OPERATION", "severity": "MEDIUM", "message": f"{o.operation_type} de {o.amount} en attente de validation.", "created_at": o.created_at.isoformat()} for o in pending_ops])


@router.get("/audit-trail")
def audit_trail(limit: int = Query(50, ge=1, le=200)):
    import json
    audit_path = Path("audit_log.jsonl")
    if not audit_path.exists():
        return []
    lines = audit_path.read_text(encoding="utf-8", errors="replace").splitlines()[-limit:]
    entries = []
    for line in reversed(lines):
        line = line.strip()
        if not line:
            continue
        try:
            entries.append(json.loads(line))
        except Exception:
            entries.append({"raw": line})
    return entries
