from __future__ import annotations

import importlib
import sys
from pathlib import Path
from typing import Any

BACKEND_DIR = Path(__file__).resolve().parents[2]
ML_DIR = BACKEND_DIR / "aegis_ml"
if str(ML_DIR) not in sys.path:
    sys.path.insert(0, str(ML_DIR))

_BLUE = None
_GOV = None
_AUDIT = None


def _modules() -> tuple[Any, Any, Any]:
    global _BLUE, _GOV, _AUDIT
    if _BLUE is None:
        _BLUE = importlib.import_module("agent_blue_team")
        _GOV = importlib.import_module("agent_governance")
        _AUDIT = importlib.import_module("agent_audit")
    return _BLUE, _GOV, _AUDIT


def evaluate_flow(
    *,
    text: str,
    channel: str,
    tx_type: str | None = None,
    tx_amount: float | None = None,
    human_decision: str = "PENDING",
    record_audit: bool = False,
) -> dict[str, Any]:
    blue, gov, audit = _modules()
    state: dict[str, Any] = {
        "text": text or "",
        "channel": channel,
        "tx_type": tx_type,
        "tx_amount": tx_amount,
        "human_decision": human_decision,
    }
    state = blue.node_blue_team(state)
    state = gov.node_governance(state)
    if record_audit:
        state = audit.node_audit(state)
    return state


def map_severity(alert_level: str | None) -> str:
    if alert_level == "CRITIQUE":
        return "CRITICAL"
    if alert_level in {"ELEVE", "A_VERIFIER"}:
        return "HIGH"
    return "LOW"