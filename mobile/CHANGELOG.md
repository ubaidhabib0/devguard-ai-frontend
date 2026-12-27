# Changelog

## 0.3.6+9 — university staging candidate

- Display DevGuard-AI on all five platforms with individual launcher icons. Keep the environment banner and separate staging identifiers.
- New passwords require 6–128 characters, uppercase and lowercase English letters, a digit and ASCII punctuation. Existing sign-in is unchanged.

## 0.3.5+8 — staging candidate

- Add the UBIX shield and code mark to sign-in and dashboard screens, with Android legacy, adaptive and themed launcher icons.
- Identify Shield AI screening in staging. Keep production messaging independent of the selected provider.
- Use hosted macOS 15 Intel runners for Apple builds following repeated ARM64 allocation failures. Preserve native tests and package verification.

## Unreleased staging distribution automation

- Enabled Shield v1 phishing checks for staging and verified URL privacy,
  reputation opt-out and cross-account PDF isolation through the live API
  and Flutter client.
- Added a private staging inbox check for email verification, password reset,
  code replay rejection and session revocation. Live delivery requires a
  verified sender, restricted provider key and approved test mailbox.

- Isolated live Render API and Flutter transport acceptance passed.
- Separate, checksummed staging artifact workflow with pinned HTTPS origin,
  distinct Android/Apple package IDs and portable desktop distributions.
- Pin macOS runner to the known standard macOS 15 image after repeated
  cancellation before runner allocation; successful build still required.
- Email delivery transport can use HTTPS on free Render; actual sender,
  inbox delivery and production signing remain external acceptance gates.

## 0.3.4+7 — development candidate (not released)

- Added email verification and authenticator MFA with encrypted server-side secrets, persistent replay protection, backup codes, and session revocation.
- Added web account security controls, password recovery, Flutter identity settings, and real HTTP MFA contract tests.
- Improved Android emulator startup diagnostics with one narrowly scoped transport-only retry; functional failures remain fatal.
- Payments and Shield integration unchanged.

## 0.3.3+6 — development candidate (not released)

- Added opt-in password recovery via a short-lived, single-use emailed code and durable operator-reviewed account closure requests with explicit withdrawal.
- Added isolated contract, API and widget regressions. Recovery delivery and closure operations require authorized operator configuration.
- Backend PDF export retains structured report contents with a safer text-only renderer and independent PDF parsing tests. Unsupported font glyphs are displayed as Unicode code-point escapes.
- No Shield merge, production deployment, merchant activation or signed release.

## 0.3.2+5 — development candidate (not released)

- Added separate build-time HTTPS staging mode with an anonymous backend identity check before any account data leaves the client, a persistent staging label, and no desktop checkout link.
- Added password-confirmed self-deletion for eligible unbilled accounts. Disabled by default on the backend; linked billing and administrative accounts require operator-reviewed closure.
- Added transport, UI and real HTTP regressions and documented the isolated staging device acceptance process.
- No production deployment or payment changes.

## 0.3.1+4 — verified development candidate (not a production release)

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

The 0.3.1+4 candidate passed all eight jobs and all nine package checks in [run 50675002213](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/50675002213). No public production v1.0.0 release has been authorized by this changelog.
