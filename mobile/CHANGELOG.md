# Changelog

## 0.3.1+4 — development candidate (not released)

- Added current-password-confirmed account password changes, backed by the
  independent native-session API candidate; successful changes revoke sessions.
- Hardened in-memory session transitions against late responses from old sessions.
- Added real HTTP contract coverage with isolated synthetic accounts, archive
  assessments, PDF exports, ownership, billing-disabled behavior and revocation.
- Added Android AAB, Windows MSI, Linux DEB and macOS DMG development packaging
  alongside the existing five artifacts. CI verifies package contents, hashes and
  the aggregate candidate index.
- Documented installation, known limits, troubleshooting and draft privacy notice.
- Shield integration unchanged; this candidate does not enable real payments
  or authorize any deployment.

## 0.3.0 — prior development candidate

- Native application and shared tests for Android, Windows, Linux, macOS and iOS.
- Responsive dashboard, assessment workflows, file selection, PDF exports,
  account/session controls and read-only billing views.
- Five platform builds and native integration smoke tests passed in
  [run 50666959756](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/50666959756).

No public production v1.0.0 release has been authorized by this changelog.
