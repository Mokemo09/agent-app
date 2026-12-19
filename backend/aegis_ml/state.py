# state.py
from typing import TypedDict


class AegisState(TypedDict, total=False):
    # Entrée / scénario
    text: str
    channel: str

    # Contexte transactionnel optionnel
    step: int
    tx_type: str
    tx_amount: float
    oldbalanceOrg: float
    newbalanceOrig: float
    oldbalanceDest: float
    newbalanceDest: float

    # Signaux Blue Team (phishing, statistiques, smishing, transaction)
    ml_proba: float
    ml_threshold: float
    ml_suspect: bool
    stat_details: dict
    stat_anomaly: bool
    smishing_cues: list[str]
    smishing_flag: bool
    tx_proba: float | None
    tx_suspect: bool
    tx_risk_reason: str
    alert_level: str

    # Gouvernance & décision humaine
    soc_summary: str
    requires_human: bool
    human_decision: str
    action_taken: str

    # Audit
    audit_recorded: bool