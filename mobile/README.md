# DevGuard-AI — native client (development 0.3.6+9)

Flutter application for Android, Windows, Linux, macOS and iOS, sharing the
production DevGuard API and existing user accounts. This is a new development
candidate, not a signed or store-ready release. The existing Next.js web app
remains the web platform. No new backend, database, credentials or payment
configuration are created.

## Run locally

Install Flutter 3.50.3, Python 3.12 and the SDK for your OS.

```sh
cd mobile
bash bootstrap.sh
flutter analyze
flutter test
flutter run -d DEVICE_ID --dart-define=DEVGUARD_STAGING=true \
  --dart-define=DEVGUARD_STAGING_ORIGIN=https://devguard-ai-staging.onrender.com
```

Replace `DEVICE_ID` with a target from `flutter devices`. Confirm the staging banner before using synthetic accounts. Omitting both defines selects the official API.

On Windows, use Git Bash with Python and Flutter on PATH. The bootstrap copies
only native runner templates from the pinned SDK and enables Android/macOS
network access and macOS user-selected file access. Use `flutter devices` to list targets. Once runners exist, use
`flutter pub get --enforce-lockfile` instead of rerunning bootstrap.

## Functional scope
- Responsive dashboard, account registration/sign-in, quota and recent scans.
- Repository URL assessment, authorized website transport/redirect/header
  assessment, and the current DevGuard phishing assessment.
- Account-owned assessment history, type/status filters, pagination, detail, findings,
  verdicts and bounded status polling.
- Clickable status distribution with real overview counts, including queued assessments.
- Explicitly authorized project ZIP upload (15 MiB maximum) and account-owned PDF report export to a user-selected location. The file picker uses system dialogs and is not a broad storage permission. The app does not automatically cache reports.
- Official HTTPS origin fixed in normal builds; separate, clearly labelled staging builds verify backend identity before transmitting account data; in-memory bearer only; no production
  credentials or service keys in the app. Errors are sanitized and writes are
  not automatically retried.
- Local sign-out clears the token. Explicit all-device sign-out and password changes invoke the independent backend draft PR; deployment approval is required. Successful password changes require signing in again. Eligible unbilled accounts can self-delete when the backend feature flag is explicitly enabled; billing-linked accounts can request operator-reviewed closure when enabled. Recovery is opt-in via a one-time email code. A closure request is not account deletion or subscription cancellation.
- Opt-in email verification, authenticator MFA enrollment and sign-in challenge, one-time backup codes, and password-confirmed factor disable. Identity changes revoke prior sessions.
- Read-only billing provider status and Safepay payment history. Direct-desktop builds can open the existing browser workspace (no token transfer); mobile/store builds do not sell subscriptions.

The app uses the DevGuard phishing endpoint. Staging routes screening to
Shield. Production routing requires separate operator approval.
Provider lookups remain opt-in and the UI never claims a URL is guaranteed safe.

CI builds development packages and gates their upload on native integration tests and SHA-256 checks. The new real HTTP contract starts a disposable API with synthetic accounts, ZIP and PDF, without contacting production. Physical testing, store signing, native file picker and PDF-save device tests, mobile store billing policy, operator closure review, production sender verification, accessibility review and physical authenticator testing remain release gates. iOS unsigned build is not installable on
an ordinary iPhone. No paid service or signing account is required for the
current CI builds.

See [release gates](RELEASE-CHECKLIST.md), [installation](INSTALL.md), [troubleshooting](TROUBLESHOOTING.md), [changelog](CHANGELOG.md), [draft privacy notice](PRIVACY.md), and [staging device testing](STAGING.md).

To run the isolated API contract, install the backend's locked requirements into a separate Python environment, then run `python scripts/local_api_smoke.py --backend ../../devguard-ai-backend --python /path/to/venv/bin/python --flutter` from this directory. The pinned backend revision is recorded in the workflow. Omit `--flutter` for the Python HTTP checks only.
