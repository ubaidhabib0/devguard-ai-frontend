# Isolated staging and device acceptance

Normal builds retain the fixed official DevGuard API. Staging is a separate,
explicit build-time mode with an HTTPS origin, a visible staging label, and
disabled browser billing links. There is no user-editable server setting.
Before every request carrying account data, the client verifies the same HTTPS
origin's anonymous staging identity response. Missing, redirected or
non-staging proof is rejected before credentials or a bearer are transmitted.

## Prerequisites

- The operator provisions an isolated staging backend and separate migrated
  PostgreSQL database with separate secrets, as described in
  [backend staging setup](https://github.com/ubaidhabib0/devguard-ai-backend/blob/feature/devguard-native-session-revocation/docs/STAGING_SETUP.md).
- An actual authorized staging HTTPS origin (not a production service),
  ordinary certificate validation, and synthetic test accounts.
- Flutter 3.50.3, target SDK and a compatible connected test device.

Confirm the staging API's health and environment proof first. From the
mobile directory run bootstrap once, then on each device:

```sh
flutter devices
flutter run -d DEVICE_ID --dart-define=DEVGUARD_STAGING=true \
  --dart-define=DEVGUARD_STAGING_ORIGIN=https://devguard-ai-staging.onrender.com
```

The URL above is the provisioned isolated Render API, with payments disabled. Never
supply real secrets using dart-define; build settings are not secrets. The
origin must have HTTPS, a DNS hostname, standard port, no credentials, path,
query or fragment. The known production API/web origins are rejected.
Use ordinary SDK development signing for physical Apple testing. Do not
bypass platform trust, TLS checks or device security restrictions.

## Device acceptance record

For each Android, Windows, Linux, macOS and iOS target, record the device OS,
candidate commit, build identifier, staging URL and sanitized evidence.
Do not label a test passed until observed on the actual device.

| Workflow | Expected outcome |
| --- | --- |
| Startup | Clearly visible STAGING notice, no production billing link; proof from deployed server. |
| Login and registration | Synthetic account works, errors are sanitized; invalid staging proof blocks account data. |
| ZIP and reports | Authorized synthetic project uploads; completed report and PDF open/save using actual OS dialogs. |
| Account isolation | Second synthetic account cannot view the first account's report or PDF. |
| Session | Password change, expired token and all-device sign-out revoke old sessions. |
| Deletion | Opt-in eligible test account removes owned assessments and rejects old credentials; second account unaffected. |
| Billing | Configuration unconfigured; no real checkout or merchant interaction. |
| Resilience | Airplane mode, timeout, server restart and reconnect; no unintended write retry. |
| Accessibility | Small screen, increased text size, keyboard focus and screen reader. |
| Performance | Record startup, sign-in, queue duration and PDF export on a representative device. |

The [backend live HTTPS acceptance](https://github.com/ubaidhabib0/devguard-ai-backend/actions/runs/51413382424) and [Flutter live transport test](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/51413816549) passed against the deployed staging instance. CI's isolated HTTP contract and fixture-based native smoke tests are complementary. None replaces this device matrix. Do not use real customer data, real
provider payments or production accounts. Keep the staging app distinct
from production-signed distributions.

## Account lifecycle acceptance

Use only synthetic accounts. Enable reviewed closure requests on an isolated migrated staging database. Request review with current password and typed confirmation, check pending state, withdraw, and verify a second account cannot see the request. An authorized operator must test review and resolution without deleting payment records or cancelling real subscriptions. Recovery is disabled unless an approved verified email service is configured. For a separately approved delivery test, send a code only to a controlled mailbox; confirm expiry, single use, session revocation, and sign-in with the new password. The generic 202 is not delivery evidence. Never log or paste credentials or codes into test results.

## Identity security acceptance

For synthetic users only, apply migration 0005 and configure a separately protected MFA key. Test enrollment with a real authenticator app, reject reused codes, use and reject reuse of backup codes, verify cross-device session invalidation, disable the factor with password and fresh code, and verify recovery cannot bypass MFA. Actual email verification/recovery delivery requires a verified mail provider and controlled mailbox; for free Render use the backend's optional HTTPS email transport. Do not test with live customer accounts or activate payments.


## Downloadable staging-only packages

Use the [isolated staging package workflow](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/workflows/devguard-staging-packages.yml).
Select successful checksummed artifacts for the OS you need, never mix revisions.
These packages embed the fixed Render HTTPS origin and staging banner and disable
payment controls. Android uses a distinct application ID; Apple builds use
separate bundle identifiers. Desktop staging artifacts are portable, not MSI or
DEB installations, to avoid overwriting a normal build. The iOS archive is
unsigned and not installable; use the simulator/source run or authorized signing.
No staging artifact is a production-signed distribution. The manifest and
SHA-256 file identify the commit, staging origin and bytes, not publisher trust.
Use the physical device acceptance record above and only synthetic accounts.
