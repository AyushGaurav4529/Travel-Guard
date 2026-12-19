# TravelGuard AI

Flutter app (`mobile/`) and Python API (`backend/`).

**Status:** backend tested. The Flutter code has NOT been compiled or run yet;
the first build (below) is that test.

## 1. Run the server on your computer
    cd backend
    python -m venv .venv && . .venv/bin/activate      # Windows: .venv\Scripts\activate
    pip install -r requirements-dev.txt
    python -m pytest tests
    python -m app.manage seed                          # sample data
    uvicorn --factory app.main:create_app --port 8000

## 2. Run the app (needs Flutter and Android Studio)
    cd mobile
    flutter create --platforms=android,ios --org com.yourcompany --project-name travelguard .
    python tool/setup_platforms.py
    flutter pub get
    flutter analyze
    flutter test
    flutter run                                        # Android emulator
On a real phone or iOS simulator add `--dart-define=API_BASE_URL=http://<address>:8000`
(start uvicorn with `--host 0.0.0.0`, trusted Wi-Fi only).

## No Flutter installed? Build the APK on GitHub
Upload this folder to a new GitHub repository (include the hidden `.github` folder).
Open Actions, open the run, download `travelguard-test-apk`. Set the repository
variable `API_BASE_URL` to your server address first, or the APK only works in an emulator.
If the run fails, copy the error log back to your assistant to get it fixed.

## Make yourself admin
Register in the app, then: `python -m app.manage make-admin you@example.com`

## 3. Put the server online
On a Linux server with Docker and a domain pointing at it:

    DOMAIN=api.yourdomain.com docker compose up -d --build
    docker compose exec api python -m app.manage seed
    docker compose exec api python -m app.manage make-admin you@example.com
The Docker setup has not been run yet.

Release build:

    flutter build appbundle --release --dart-define=API_BASE_URL=https://api.yourdomain.com
Set up your own upload key first: https://docs.flutter.dev/deployment/android
(iOS needs a Mac and an Apple developer account.)

## Data safety
- Deleting a trip moves it to the bin; it can be restored. Edits keep earlier versions (Undo).
- Admins can disable users and hide places/prices, not erase them. Hide/restore is an API call
  (`DELETE /admin/places/{id}`, `POST /admin/places/{id}/restore`, same for prices).
- Permanent erasure happens only when a user confirms account deletion with their password.
- Database triggers block other deletes of user and content data. Anyone with direct server
  access can still bypass this, so restrict access.
- Backups run daily and are never auto-deleted. Copy them OFF the server, watch disk space,
  and set a retention period (erased accounts remain in old backups).
- Restore: stop all services, replace the database file with a backup, remove any
  `-wal`/`-shm` files beside it, start again. Practise this before launch.

## Security in place
Argon2 password hashing; random tokens stored only as hashes, with expiry and rotation;
encrypted token storage on the phone; login lockout and rate limits; per-user access checks;
parameterised SQL; input validation and size limits; HTTPS required for release builds;
audit log. This has not had an independent security review.

## Before a public launch
- [ ] Successful build, then testing on real phones
- [ ] Replace ALL sample places and prices with verified data
- [ ] Complete the privacy policy (`/privacy` in `backend/app/main.py`) and add terms
- [ ] Web page for account deletion requests (Google Play asks for one)
- [ ] App icon, store listing, signing key
- [ ] Independent security test; server monitoring
- [ ] Weather: Open-Meteo's free tier is non-commercial only (or set `TG_WEATHER=0`)

## What is and is not "AI"
All four modules use transparent rules, not a trained model.
- TripShield: you report the delay/closure/weather; it proposes a new plan. A rain forecast
  is shown when available. No live train or traffic feed.
- ScamShield: compares with stored ranges. Score = 100 if not above range, else 100 x midpoint / quote.
- LocalLens: ranks stored places by time, budget, interests, crowd and rain.
- CrowdSense: estimate from popularity and time of day, plus visitor reports. Not live counts.

## Scaling limit
One server, one process, SQLite. Suitable for a pilot. For heavy traffic move to PostgreSQL
and a shared rate limiter.

## Not included
Email verification, push notifications, maps/GPS, languages other than English, payments.
