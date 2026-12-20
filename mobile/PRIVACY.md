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
sessions. Account access and security operations are subject to request limits.

## Assessments and reports

DevGuard processes repository URLs, authorized website targets, project ZIP
archives and suspicious URLs that the user chooses to submit. Uploads may
contain sensitive material; submit only authorized projects without secrets
or unnecessary personal data. The server stores assessment records and findings
in its database. The worker discards queued ZIP payloads and full URL options
on completion, failure or expiration. Reports remain associated with the
account. Website assessments retain the requested target path. For new phishing
assessments, history retains only the normalized origin; local heuristics use
derived indicators. If an optional reputation lookup is explicitly approved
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

An approved account deletion/export/request procedure, retention timetable
(including billing obligations), contact details and processor list are
outstanding release requirements. Do not claim deletion is implemented until
the end-to-end workflow and legal review are complete. Do not disclose account
credentials or reports through public GitHub issues.
