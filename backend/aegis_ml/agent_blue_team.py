from pathlib import Path as _AegisPath
_AEGIS_DIR = _AegisPath(__file__).resolve().parent
import re
from pathlib import Path
import joblib
import pandas as pd
from state import AegisState

# 1. Chargement unique de l'artefact Module 1 (texte / canal)
ARTIFACT_PATH = Path("phishing_detector_artifact.joblib")
artifact = joblib.load(
    ARTIFACT_PATH if _AegisPath(ARTIFACT_PATH).exists() else str(_AEGIS_DIR / _AegisPath(ARTIFACT_PATH).name)
)

if isinstance(artifact, dict):
    model = artifact.get("model") or artifact.get("pipeline")
    TAU_STAR = float(artifact.get("threshold", 0.53))
else:
    model = artifact
    TAU_STAR = 0.53

# 1b. Chargement optionnel de l'artefact Phase 2 (PaySim)
PAYSIM_ARTIFACT_PATH = Path("paysim_artifact.joblib")
tx_model = None
TX_THRESHOLD = 0.50

if PAYSIM_ARTIFACT_PATH.exists():
    tx_artifact = joblib.load(PAYSIM_ARTIFACT_PATH)
    if isinstance(tx_artifact, dict):
        tx_model = tx_artifact.get("model")
        TX_THRESHOLD = float(tx_artifact.get("threshold", 0.50))
    else:
        tx_model = tx_artifact

# 2. Repères statistiques du Module 2 (calibrés sur le trafic légitime)
MEDIAN_LEN = 106.5
Q1_LEN = 42.0
Q3_LEN = 3438.2
IQR_LEN = Q3_LEN - Q1_LEN
LOWER_TUKEY = Q1_LEN - 1.5 * IQR_LEN
UPPER_TUKEY = Q3_LEN + 1.5 * IQR_LEN  # ~8532.6
MAD_LEN = 84.5

# 3. Signal complémentaire : smishing / canal bancaire + repli transactionnel
SMISHING_PATTERNS = [
    r"\botp\b",
    r"compte.*(bloqu|suspend|ferm)",
    r"(mot de passe|pin|code secret)",
    r"https?://\S+",
    r"\b\w+-securite\.\w+",
]

HIGH_RISK_TX_TYPES = {"TRANSFER", "CASH_OUT"}
TX_AMOUNT_FALLBACK_THRESHOLD = 5000.0


def detect_smishing_cues(text: str) -> list[str]:
    """Détecte les indices de smishing ou d'usurpation de canal bancaire."""
    lowered = (text or "").lower()
    return [pat for pat in SMISHING_PATTERNS if re.search(pat, lowered)]


def is_stat_anomaly(text: str) -> dict:
    """Module 2 : vérifie si la longueur du texte est anormale (Tukey IQR / MAD)."""
    length = len(text or "")
    out_iqr = (length < LOWER_TUKEY) or (length > UPPER_TUKEY)
    z_mod = 0.6745 * (length - MEDIAN_LEN) / MAD_LEN if MAD_LEN > 0 else 0.0
    out_mad = abs(z_mod) > 3.5

    return {
        "length": length,
        "z_mod": round(z_mod, 2),
        "anomaly": bool(out_iqr or out_mad),
    }


def score_transaction(state: dict) -> tuple[bool, float | None, str]:
    """Phase 2 : évalue la transaction via PaySim si disponible, sinon règle de repli."""
    tx_type = state.get("tx_type")
    tx_amount = state.get("tx_amount")
    if tx_type is None and tx_amount is None:
        return False, None, ""

    tx_type_norm = str(tx_type or "").upper()
    amount = float(tx_amount or 0.0)
    step = int(state.get("step") or 1)

    if tx_model is not None:
        df_tx = pd.DataFrame([{"step": step, "type": tx_type_norm, "amount": amount}])
        tx_proba = float(tx_model.predict_proba(df_tx)[0][1])
        tx_suspect = tx_proba >= TX_THRESHOLD
        reason = f"PaySim {tx_type_norm} ({amount}) p={tx_proba:.2f}" if tx_suspect else ""
        return tx_suspect, round(tx_proba, 4), reason

    tx_suspect = (tx_type_norm in HIGH_RISK_TX_TYPES and amount >= TX_AMOUNT_FALLBACK_THRESHOLD) or (
        amount >= TX_AMOUNT_FALLBACK_THRESHOLD * 3
    )
    reason = f"Règle {tx_type_norm} atypique ({amount})" if tx_suspect else ""
    return tx_suspect, None, reason


def node_blue_team(state: AegisState) -> AegisState:
    """
    Nœud Blue Team : combine Module 1 (ML), Module 2 (IQR/MAD),
    signal smishing/canal bancaire et corrélation transactionnelle optionnelle.
    """
    text = state.get("text", "")
    channel = (state.get("channel") or "").lower()

    # Module 1 : probabilité de phishing
    proba = float(model.predict_proba([text])[0][1])
    tau = round(TAU_STAR, 4)
    ml_suspect = proba >= TAU_STAR

    # Module 2 : anomalie statistique robuste
    stats = is_stat_anomaly(text)
    stat_anomaly = stats["anomaly"]

    # Signal complémentaire smishing / canal bancaire
    cues = detect_smishing_cues(text) if channel in ("sms", "email", "") else []
    smishing_flag = len(cues) >= 2 or (channel == "sms" and len(cues) >= 1 and proba >= 0.30)

    # Croisement / Triage en 4 niveaux
    if ml_suspect and stat_anomaly:
        level = "CRITIQUE"
    elif ml_suspect or smishing_flag:
        level = "ELEVE"
    elif stat_anomaly or len(cues) == 1:
        level = "A_VERIFIER"
    else:
        level = "NORMAL"

    # Corrélation transactionnelle optionnelle (Phase 2)
    tx_suspect, tx_proba, tx_reason = score_transaction(state)
    if tx_suspect:
        if level in ("ELEVE", "A_VERIFIER") or (ml_suspect or smishing_flag):
            level = "CRITIQUE"
        elif level == "NORMAL":
            level = "ELEVE"

    return {
        **state,
        "ml_proba": round(proba, 4),
        "ml_threshold": tau,
        "ml_suspect": ml_suspect,
        "stat_details": stats,
        "stat_anomaly": stat_anomaly,
        "smishing_cues": cues,
        "smishing_flag": smishing_flag,
        "tx_proba": tx_proba,
        "tx_suspect": tx_suspect,
        "tx_risk_reason": tx_reason,
        "alert_level": level,
    }


if __name__ == "__main__":
    test_state: AegisState = {
        "text": "URGENT Rawbank : votre compte sera bloqué, cliquez ici pour valider votre OTP !",
        "channel": "sms",
        "tx_type": "TRANSFER",
        "tx_amount": 12000.0,
        "human_decision": "PENDING",
    }
    print(node_blue_team(test_state))
