from state import AegisState


def build_soc_summary(state: AegisState) -> str:
    """Produit un résumé court et lisible pour l'analyste SOC."""
    level = state.get("alert_level", "NORMAL")
    proba = state.get("ml_proba", 0.0)
    tau = state.get("ml_threshold", 0.53)
    stats = state.get("stat_details") or {}
    length = stats.get("length", len(state.get("text", "")))
    z_mod = stats.get("z_mod", 0.0)
    anomaly = state.get("stat_anomaly", False)

    reasons = []
    if proba >= tau:
        reasons.append(f"score phishing {proba:.2f} >= seuil {tau:.2f}")
    if anomaly:
        reasons.append(f"écart de forme ({length} car., Z_mod={z_mod})")
    if state.get("tx_amount") is not None:
        reasons.append(f"opération {state.get('tx_type', 'TX')} de {state['tx_amount']}")

    cause = " ; ".join(reasons) if reasons else "aucun signal dominant"
    return f"[{level}] Alerte à traiter : {cause}."


def node_governance(state: AegisState) -> AegisState:
    """
    Nœud Gouvernance / Human-in-the-Loop.
    Prépare le résumé SOC et signale si une validation humaine est requise.
    """
    level = state.get("alert_level", "NORMAL")
    summary = build_soc_summary(state)
    current_decision = state.get("human_decision")

    # Cas 1 : décision humaine déjà fournie (ex: clic « Bloquer » ou « Autoriser » dans Flask)
    if current_decision in ("APPROVE_BLOCK", "ALLOW"):
        return {
            **state,
            "soc_summary": summary,
            "requires_human": False,
            "action_taken": "BLOCKED_QUARANTINE" if current_decision == "APPROVE_BLOCK" else "ALLOWED_WITH_LOG",
        }

    # Cas 2 : CRITIQUE ou ELEVE -> pause obligatoire avant action irréversible
    if level in ("CRITIQUE", "ELEVE"):
        return {
            **state,
            "soc_summary": summary,
            "requires_human": True,
            "human_decision": "PENDING",
            "action_taken": "AWAITING_HUMAN_APPROVAL",
        }

    # Cas 3 : A_VERIFIER ou NORMAL -> pas de blocage brutal
    if level == "A_VERIFIER":
        return {
            **state,
            "soc_summary": summary,
            "requires_human": False,
            "human_decision": current_decision or "ALLOW",
            "action_taken": "QUEUED_FOR_REVIEW",
        }

    return {
        **state,
        "soc_summary": summary,
        "requires_human": False,
        "human_decision": current_decision or "ALLOW",
        "action_taken": "ALLOWED",
    }