"""Crée des données de démonstration et affiche un token JWT admin.

Usage (depuis le dossier backend) :
    set SECRET_KEY=une-chaine-secrete        (Windows cmd)
    $env:SECRET_KEY="une-chaine-secrete"     (PowerShell)
    python seed.py
"""
import hashlib
import os
import secrets
from datetime import datetime, timedelta, timezone

import jwt

from app.core.database import Base, SessionLocal, engine
from app.models.models import Account, SecurityEvent, Transaction, User


def hash_pw(pw: str) -> str:
    salt = secrets.token_hex(8)
    return salt + "$" + hashlib.pbkdf2_hmac("sha256", pw.encode(), salt.encode(), 100_000).hex()


def main():
    key = os.getenv("SECRET_KEY")
    if not key:
        raise SystemExit("Définis d'abord la variable SECRET_KEY.")

    Base.metadata.create_all(bind=engine)
    db = SessionLocal()
    agent = db.query(User).filter_by(email="agent@bankshield.io").first()
    if not agent:
        agent = User(full_name="Amadou Agent", email="agent@bankshield.io",
                     password_hash=hash_pw("Agent!2026"), role="AGENT")
        db.add(agent)
        db.commit()
        print("Compte agent de démonstration créé (agent@bankshield.io / Agent!2026).")
    admin = db.query(User).filter_by(role="ADMIN").first()
    if admin:
        print("Base déjà remplie, administrateur existant réutilisé.")
    else:
        now = datetime.now(timezone.utc)
        admin = User(full_name="Admin BankShield", email="admin@bankshield.io",
                     password_hash=hash_pw("ChangeMe!2026"), role="ADMIN")
        db.add(admin)
        existing_emails = {u.email for u in db.query(User).all()}
        demo_clients = [("Awa Diallo", "awa.diallo@mail.com"),
                        ("Jean Moreau", "jean.moreau@mail.com"),
                        ("Sara Benali", "sara.benali@mail.com")]
        for name, email in demo_clients:
            if email not in existing_emails:
                db.add(User(full_name=name, email=email, password_hash=hash_pw("Client!2026"), role="CLIENT"))
        db.flush()
        clients = [db.query(User).filter_by(email=email).one() for _, email in demo_clients]
        for index, client in enumerate(clients):
            if not db.query(Account).filter_by(user_id=client.id).first():
                db.add(Account(user_id=client.id, balance=1000 * (index + 1)))
        db.flush()
        accounts = [db.query(Account).filter_by(user_id=client.id).one() for client in clients]
        if not db.query(Transaction).first():
            a, b, c = accounts
            db.add_all([
                Transaction(sender_account_id=a.id, receiver_account_id=b.id, amount=250, status="COMPLETED", created_at=now - timedelta(minutes=12)),
                Transaction(sender_account_id=c.id, receiver_account_id=a.id, amount=9800, status="BLOCKED", created_at=now - timedelta(hours=1)),
                Transaction(sender_account_id=b.id, receiver_account_id=a.id, amount=45.9, status="COMPLETED", created_at=now - timedelta(hours=3)),
                SecurityEvent(event_type="BRUTE_FORCE", severity="CRITICAL", description="12 tentatives de connexion échouées en 2 min.", created_at=now - timedelta(minutes=20)),
                SecurityEvent(event_type="SUSPICIOUS_TRANSFER", severity="HIGH", description="Virement de 9 800 USD bloqué.", created_at=now - timedelta(hours=1)),
                SecurityEvent(event_type="NEW_DEVICE", severity="MEDIUM", description="Connexion depuis un nouvel appareil.", created_at=now - timedelta(hours=4)),
            ])
        db.commit()
        print("Données de démonstration créées ou complétées.")

    token = jwt.encode({"sub": str(admin.id)}, key, algorithm="HS256")
    print("\nToken admin (à passer à ApiAdminRepository) :\n" + token)
    agent_token = jwt.encode({"sub": str(agent.id)}, key, algorithm="HS256")
    print("\nToken agent (à passer à ApiAgentRepository) :\n" + agent_token)


if __name__ == "__main__":
    main()
