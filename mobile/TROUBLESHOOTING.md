# Troubleshooting

| Symptom | Safe next step |
| --- | --- |
| API unavailable or first request slow | Confirm network access and check the [API health endpoint](https://devguard-ai-backend-ylat.onrender.com/api/v1/health). A free hosting instance may take time to start; wait before retrying. A health check does not prove signed-in workflows work. |
| Session expired (401) | Sign in again. Tokens are kept in memory; password change and server-side revocation invalidate older sessions. |
| Password change or all-device logout unavailable | Check the in-app environment banner. Staging supports both actions. Verify the intended API revision and connection before retrying. Local sign-out clears only this app’s token. |
| ZIP rejected (413/422) | Use a standard ZIP (stored or Deflate) no larger than 15 MiB, containing an authorized project. Do not upload credentials, sensitive code or unsupported ZIP formats. |
| Assessment queued or failed | View its status in history; do not repeatedly resubmit to bypass rate limits or allowances. |
| PDF cannot be saved | Choose a writable folder in the native system file dialog; verify available disk space and the completed assessment. Never grant unnecessary broad file permissions. |
| Billing unavailable | Provider checkout may be disabled. Do not enter card details or send money outside the validated official payment process. |
| Installation blocked | Verify same-run SHA-256, OS/architecture compatibility and publisher trust. Development packages are not production-signed. Do not disable OS protection. |
| iOS ZIP cannot install | It is an unsigned device bundle, not an IPA. Build a properly signed test version with the Apple development team. |

If Android rejects an update, compare the installed and downloaded package
signing certificates. Development builds may be signed with different keys.
Save any local test files before removing a previous staging build. Never
uninstall an unrelated app or disable device protection to install an APK.

Report errors through the project's issue tracker with OS/version, candidate
commit, workflow link, HTTP status and sanitized reproduction steps. Never attach
tokens, passwords, unredacted reports, payment references or project archives to
a public issue.

## Authenticator and email

If your authenticator code was already used, wait for the next 30-second code; check automatic time synchronization. Backup codes work once. Repeated invalid attempts temporarily lock factor checks. A password reset cannot disable MFA. If all factors are lost, contact the approved account support channel; do not share credentials, setup keys or codes in public issues. If identity-email delivery is unavailable, the service operator must configure and verify an approved mail sender.

## Verification or reset message missing

Confirm the account address and check spam. Wait two minutes before requesting
another code. Use the latest code for its original purpose within 15 minutes.
An accepted request does not confirm that an account exists or that mail
was delivered. Only the approved test mailbox receives staging messages.
After resetting your password, sign in again on every device. Keep your
authenticator or a backup code available. Never send codes to support.

## Shield screening unavailable

Try again after a short delay. An unavailable scanner gives no verdict.
Operators should check both service health reports and the linked environment
group without copying credential values into logs or support tickets.
