
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import inspect, text

from app.core.database import Base, engine
from app.models import models
from app.routers import admin, agent, auth, client

app = FastAPI(
    title="RawbankShield IA",
    description="Mini-banque fictive et plateforme de cyber-résilience",
    version="1.0.0"
)

# Autorise l'application Flutter Web en développement local. En production,
# remplace cette règle par les domaines exacts de l'application.
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

Base.metadata.create_all(bind=engine)

# Small additive migration for existing local databases.
if "note" not in {column["name"] for column in inspect(engine).get_columns("transactions")}:
    with engine.begin() as connection:
        connection.execute(text("ALTER TABLE transactions ADD COLUMN note VARCHAR(160) NOT NULL DEFAULT ''"))

app.include_router(admin.router)
app.include_router(auth.router)
app.include_router(agent.router)
app.include_router(client.router)


@app.get("/")
def home():
    return {
        "application": "RawbankShield IA",
        "message": "Mini-banque opérationnelle"
    }


@app.get("/health")
def health():
    return {
        "status": "online",
        "database": "connected"
    }
