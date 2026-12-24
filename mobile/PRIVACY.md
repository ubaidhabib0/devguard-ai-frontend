# DevGuard AI — draft privacy notice

This draft documents current client and backend behavior. It is not an approved
public legal notice. Before distribution the operator must confirm applicable
law, the legal operator name and contact channel, retention/deletion periods,
processors and data locations, user rights, and the store data disclosures.

## Account and session data

Registration sends a name, email address and password to the DevGuard backend
over HTTPS. The backend stores a password hash rather than the raw password.
The native app keeps its bearer token in memory; it does not persist the token in
local files. The server holds account and session-version records and can revoke
sessions. A separately labelled staging build checks the designated staging
service before sending data and is intended only for synthetic accounts. Account access and security operations are subject to request limits.

## Assessments and reports

DevGuard processes repository URLs, authorized website targets, project ZIP
archives and suspicious URLs that the user chooses to submit. Uploads may
contain sensitive material; submit only authorized projects without secrets
or unnecessary personal data. The server stores assessment records and findings
in its database. The worker discards queued ZIP payloads and full URL options
on completion, failure or expiration. Reports remain associated with the
account. Website assessments retain the requested target path. For new phishing
assessments, history retains only the normalized origin; screening uses derived indicators. DevGuard staging sends the normalized
origin, consent choice and credential-presence signal to the shared UBIX
Shield API. Without reputation consent the private path and query stay out
of that request. With consent and no embedded credentials, Shield can also
receive the normalized path and query. Fragments and account tokens are
excluded. Avoid submitting private URLs. If an optional reputation lookup is explicitly approved
and a provider is configured, a full normalized URL without embedded
credentials may be sent to that provider. Older records may differ.

Reports can be exported as PDFs to a user-chosen location. DevGuard does not
automatically cache reports in the native client; exported files remain on the
device until the user removes them. No result certifies that a target is safe.

## Billing and third parties

Billing status and history are stored by the backend. The current mobile app
does not sell subscriptions. In direct desktop builds, the browser can open the
existing official billing workspace without transferring the native bearer.
If a payment provider is enabled, hosted checkout and provider processing
are separate from DevGuard; the app does not collect card details. Provider
and merchant configuration must be confirmed before production distribution.

## Retention, rights and support

The candidate has an opt-in, password-confirmed deletion operation for
eligible unbilled accounts and their owned server-side assessments. It is
disabled by default. Accounts with billing history, administrative access or
active scans are blocked; the operator must assess applicable retention and
cancellation obligations. Exported local files are not removed, and backup
or third-party records are not automatically purged. Opt-in reviewed closure requests retain the account identifier, request status and timestamps. A request does not cancel subscriptions or delete accounts. Opt-in recovery uses a short-lived hashed recovery code and sends it through an operator-configured email service; a generic acceptance response does not confirm delivery. Actual mail delivery, operator closure, export/request procedures, a retention timetable, contact details and processor list remain outstanding release requirements. Do not disclose account
credentials or reports through public GitHub issues.

## Identity security

Email verification is explicitly requested and stores a verification timestamp and a short-lived hashed challenge. Authenticator enrollment is optional and stores an encrypted per-account setup secret, hashed backup codes and attempt/replay state. Codes are displayed only during initial enrollment. Password recovery does not bypass an active authenticator. The operator must finalize retention, encryption-key custody, recovery support and actual provider disclosures before release.

When identity mail is enabled, the configured delivery provider receives the
recipient address and message containing a single-use code. Staging is
restricted to one approved mailbox. The Render configuration is prepared for
Resend. Confirm the production provider and retention terms before launch.
