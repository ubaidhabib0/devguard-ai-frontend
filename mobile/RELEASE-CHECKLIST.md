# DevGuard native release gates

## Release candidate (0.3.6+9)
- Compile five native platform targets, run static analysis and shared regression suite.
- Run native executable integration tests that verify rendered widget action callbacks with deterministic, isolated account and file-picker fixtures. Shared widget tests cover synthesized taps and typing. Native pointer, keyboard and file dialogs require physical testing. No production account creation, live payment or external security scan occurs in CI. The real HTTP contract uses isolated synthetic accounts and temporary SQLite, and the backend also tests migrated PostgreSQL separately.
- Preserve all nine development packages across five platform artifacts, SHA-256 hashes, build metadata and aggregate release index. Verify the independently downloaded files against the pinned candidate revision. The MSI is tested for install/uninstall, DEB contents are checked and the DMG is mounted read-only in CI. Hashes verify integrity, not publisher identity.
- Android development APK is debug-signed and only for testing; iOS device release artifact is unsigned and cannot be installed on ordinary iPhones.
- Windows, Linux and macOS direct-distribution builds may open the existing official DevGuard billing workspace in the system browser. No access token or payment details are passed. Mobile/store builds have no purchase CTA.
- Logout-all and password changes passed on staging. The account lifecycle backend PR remains a draft. Verify these endpoints on the intended release API before distribution.

## Staging acceptance evidence

- [Render HTTPS acceptance](https://github.com/ubaidhabib0/devguard-ai-backend/actions/runs/52168853577) verified the four assessment types, PDFs, account isolation, MFA, session revocation and synthetic account deletion. The phishing response must identify Shield v1, exclude private URL components and honor reputation opt-out.
- [Flutter live transport](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/52168524250) independently verified Shield v1 and PDF isolation through the app client. These checks use synthetic accounts. Test physical devices separately.
- The staging API and shared Shield service use a dedicated Render environment group. Keep the service credential out of client builds and repositories. Only DevGuard staging has been authorized for routing. If staging routing is rolled back, the two tests above should fail until restored.
- [All five staging packages](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/52168524443) built at frontend revision 094e6c0. Use the [device matrix](STAGING.md) for installation and manual verification. Require a complete native validation run and checksum index on the release revision separately.

The staging server accepted six-character mixed passwords and rejected
invalid changes. Existing passwords remain valid for login. Review the
minimum length and account recovery protections before public launch.
Only the approved Resend mailbox has delivery evidence. Verify the owned
sender domain and a separate production sending key before expanding delivery.

## Mandatory before a public launch
- Review backend and frontend PRs; deploy approved changes to an isolated staging environment, then production. Obtain separate approval before routing production DevGuard traffic to Shield.
- Confirm sandbox payment and webhook reconciliation using a dedicated test account. Do not enable live charges until Safepay merchant approval, production configuration, policy review and successful consented testing.
- Check Google Play and Apple App Store payment rules for the intended distribution and regions. Decide whether the mobile apps are free companion apps or require store billing; do not sidestep applicable store requirements.
- Verify opt-in eligible unbilled account deletion in staging; verify reviewed closure and withdrawal with an operator; finalize subscription cancellation, backup/provider retention, real email verification/recovery delivery, physical authenticator acceptance, secure encryption-key backup, MFA recovery support and a support request channel before store submission. Review privacy policy, terms, support contact, data disclosures, and accessibility.
- Test actual Android, Windows, macOS, Linux and iOS devices: install / launch / update; account sign-in/out; authorized assessment; ZIP picker and file-size validation; save real PDF with the native dialog; payment status display; airplane mode and retry; text scaling, keyboard and screen reader.
- Follow [the dedicated staging device test matrix](STAGING.md). Test against a staging backend using owned targets and synthetic projects (no secrets or real payment details). Confirm account isolation, HTTPS, rate limits, token expiry, session revocation and PDF contents.
- Obtain required publisher signing credentials. Android: create protected release keystore, record expected signing certificate and use signed app bundle for Google Play. Windows: code-sign EXE/installer and verify signer. macOS: Developer ID signing and notarization for direct distribution or store signing. iOS: Apple developer team, distribution certificate/profile, signed archive and TestFlight before review. Never commit credentials.
- Keep dependency lockfile and verify package hashes; generate revision-traceable packages in an isolated CI environment, review advisories and approve release. Do not publish the development artifacts as production.
- Prepare rollback: preserve last working release, validate database compatibility, confirm health endpoint, monitor service errors and billing reconciliation. Label release only after all applicable gates have evidence.
