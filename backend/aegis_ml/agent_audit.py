import json
from datetime import datetime, timezone
from pathlib import Path
from state import AegisState

AUDIT_FILE = Path("audit_log.jsonl")


def node_audit(state: AegisState) -> AegisState:
    """
    Nœud Audit / Apprentissage contrôlé.
    Enregistre l'événement et la décision humaine sans modifier tau* à chaud.
    """
    record = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "channel": state.get("channel", "unknown"),
        "text_preview": (state.get("text") or "")[:120],
        "tx_type": state.get("tx_type"),
        "tx_amount": state.get("tx_amount"),
        "ml_proba": state.get("ml_proba"),
        "ml_threshold": state.get("ml_threshold"),
        "stat_anomaly": state.get("stat_anomaly"),
        "alert_level": state.get("alert_level"),
        "requires_human": state.get("requires_human", False),
        "human_decision": state.get("human_decision", "PENDING"),
        "action_taken": state.get("action_taken", "NONE"),
    }

    with AUDIT_FILE.open("a", encoding="utf-8") as f:
        f.write(json.dumps(record, ensure_ascii=False) + "\n")

    return {
        **state,
        "audit_recorded": True,
    }


def batch_recalibrate_threshold(
    current_tau: float,
    validated_events: list[dict],
    cost_fp: float = 1.0,
    cost_fn: float = 10.0,
    max_step: float = 0.05,
) -> float:
    """
    Recalibrage HORS LIGNE / PAR LOTS uniquement (à lancer après validation SOC).
    Borne la variation de tau* pour éviter toute dérive brusque.
    """
    if not validated_events:
        return current_tau

    candidates = [round(0.30 + 0.02 * i, 2) for i in range(21)]
    best_tau = current_tau
    best_cost = float("inf")

    for tau in candidates:
        cost = 0.0
        for ev in validated_events:
            proba = float(ev.get("ml_proba", 0.0))
            is_attack = bool(ev.get("is_true_attack", False))
            pred = proba >= tau
            if pred and not is_attack:
                cost += cost_fp
            elif (not pred) and is_attack:
                cost += cost_fn
        if cost < best_cost:
            best_cost = cost
            best_tau = tau

    # Garde-fou : variation bornée autour du seuil actuel
    delta = max(-max_step, min(max_step, best_tau - current_tau))
    return round(current_tau + delta, 2)