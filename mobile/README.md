# UBIX DevGuard AI — native client (development 0.3.0)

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
flutter run -d <device-id>
```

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
- Official HTTPS origin fixed in code; in-memory bearer only; no production
  credentials or service keys in the app. Errors are sanitized and writes are
  not automatically retried.
- Local sign-out clears the token. Explicit all-device sign-out invokes the independent bearer-revocation backend PR; deployment approval is required.
- Read-only billing provider status and Safepay payment history. Direct-desktop builds can open the existing browser workspace (no token transfer); mobile/store builds do not sell subscriptions.

The Shield service integration remains in review. Until it is deployed and
enabled server-side, the app uses the existing DevGuard phishing endpoint.
Provider lookups remain opt-in and the UI never claims a URL is guaranteed safe.

CI builds unsigned/development packages. Physical testing, native Apple
integration smoke, store signing, native file picker and PDF-save device tests, mobile store billing policy, account deletion, accessibility review, locked-build verification, and live end-to-end
testing are remaining release gates. iOS unsigned build is not installable on
an ordinary iPhone. No paid service or signing account is required for the
current CI builds.

See [release gates](RELEASE-CHECKLIST.md) for the public launch checklist.
