import hashlib
import secrets

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import require_admin
from app.models.models import Account, SecurityEvent, Transaction, User

router = APIRouter(
    prefix="/admin",
    tags=["admin"],
    dependencies=[Depends(require_admin)],
)


class AgentCreate(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    email: str = Field(min_length=5, max_length=160)
    password: str = Field(min_length=10, max_length=128)


@router.get("/agents")
def agents(db: Session = Depends(get_db)):
    rows = db.scalars(select(User).where(User.role == "AGENT").order_by(User.full_name)).all()
    return [{"id": u.id, "full_name": u.full_name, "email": u.email, "role": u.role} for u in rows]


@router.post("/agents", status_code=status.HTTP_201_CREATED)
def create_agent(payload: AgentCreate, db: Session = Depends(get_db)):
    email = payload.email.strip().lower()
    if "@" not in email or "." not in email.rsplit("@", 1)[-1]:
        raise HTTPException(status_code=422, detail="Adresse e-mail invalide.")
    if db.scalar(select(User).where(User.email == email)):
        raise HTTPException(status_code=409, detail="Cette adresse e-mail est déjà utilisée.")
    salt = secrets.token_hex(8)
    digest = hashlib.pbkdf2_hmac("sha256", payload.password.encode(), salt.encode(), 100_000).hex()
    user = User(full_name=payload.full_name.strip(), email=email, password_hash=f"{salt}${digest}", role="AGENT")
    db.add(user)
    db.commit()
    db.refresh(user)
    return {"id": user.id, "full_name": user.full_name, "email": user.email, "role": user.role}


@router.get("/stats")
def stats(db: Session = Depends(get_db)):
    def count(model, *where):
        return db.scalar(select(func.count()).select_from(model).where(*where)) or 0

    volume = db.scalar(
        select(func.coalesce(func.sum(Transaction.amount), 0)).where(
            Transaction.status == "COMPLETED"
        )
    )
    return {
        "total_users": count(User),
        "total_accounts": count(Account),
        "total_transactions": count(Transaction),
        "total_volume": str(volume),
        "blocked_transactions": count(Transaction, Transaction.status == "BLOCKED"),
        "critical_events": count(SecurityEvent, SecurityEvent.severity == "CRITICAL"),
    }


@router.get("/users")
def users(limit: int = Query(100, le=500), db: Session = Depends(get_db)):
    rows = db.scalars(select(User).order_by(User.id).limit(limit)).all()
    # Jamais de password_hash / pin_hash dans la réponse.
    return [
        {"id": u.id, "full_name": u.full_name, "email": u.email, "role": u.role}
        for u in rows
    ]


@router.get("/transactions")
def transactions(limit: int = Query(100, le=500), db: Session = Depends(get_db)):
    rows = db.scalars(
        select(Transaction).order_by(Transaction.created_at.desc()).limit(limit)
    ).all()
    return [
        {
            "id": t.id,
            "sender_account_id": t.sender_account_id,
            "receiver_account_id": t.receiver_account_id,
            "amount": str(t.amount),
            "status": t.status,
            "created_at": t.created_at.isoformat(),
        }
        for t in rows
    ]


@router.get("/security-events")
def security_events(
    severity: str | None = None,
    limit: int = Query(100, le=500),
    db: Session = Depends(get_db),
):
    q = select(SecurityEvent).order_by(SecurityEvent.created_at.desc()).limit(limit)
    if severity:
        q = q.where(SecurityEvent.severity == severity.upper())
    return [
        {
            "id": e.id,
            "event_type": e.event_type,
            "severity": e.severity,
            "description": e.description,
            "created_at": e.created_at.isoformat(),
        }
        for e in db.scalars(q).all()
    ]
