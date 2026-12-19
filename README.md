# RawbankShield IA

Application Flutter et API FastAPI pour une banque de démonstration.

## Backend

Depuis `backend`, crée un environnement Python, installe `requirements.txt`, définis `SECRET_KEY`, puis lance `python seed.py` et `uvicorn app.main:app --reload`. L'API et sa documentation sont disponibles sur `http://127.0.0.1:8000` et `/docs`.

Le script d'initialisation crée des comptes de démonstration s'ils n'existent pas. Les mots de passe de démonstration sont réservés au développement local.

## Application Flutter

Depuis `mobile/bankshield_app`, exécute `flutter pub get`, puis `flutter run`. Pour Flutter Web, utilise `flutter run -d chrome --dart-define=BANKSHIELD_API_URL=http://127.0.0.1:8000`.

L'émulateur Android utilise par défaut `http://10.0.2.2:8000`. Pour un appareil physique, définis `BANKSHIELD_API_URL` à l'adresse locale de la machine qui héberge l'API.

## Rôles

- `CLIENT` : compte bancaire de démonstration.
- `AGENT` : clients, opérations, virements, demandes et alertes.
- `ADMIN` : vue d'ensemble, utilisateurs, transactions et sécurité; gestion des comptes agents.

Les clients peuvent créer leur compte depuis l'application, consulter leurs soldes et opérations, demander un virement soumis à validation, modifier leur nom et mot de passe et suivre leurs demandes d'assistance.
