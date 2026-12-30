# DevGuard-AI distribution handoff

Current engineering candidate: **0.3.6+9**, frontend source revision `7590e7b40fe2e73ae9c11094f5bc5fcd251d8e1f`. The [native validation run](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/52605886086) passed all eight jobs on 30 December 2026 (Pakistan time), including Apple native integration and verification of nine independently downloaded packages. The [web validation run](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/52605886195) passed 26 browser tests and reported zero npm dependency advisories at that time.

## Download and validate

Use the artifacts from the exact successful run above. They expire according to GitHub's retention policy. Compare each package against its included SHA-256 digest and the combined release index, then follow [platform installation](mobile/INSTALL.md). For identity, assessment, ZIP and PDF testing against the isolated API, use the separately identified [staging builds](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/runs/52168524443), not the development packages pointed at the currently deployed public API. Record the revision and intended API origin alongside every result.

## Production signing readiness

The GitHub frontend settings reported no repository or environment signing secrets on 30 December 2026. Do not upload private keys into the repository, use temporary CI certificates as publisher identity, overwrite the Android debug signature on a distributed package, or publish unsigned Apple builds as installable.

| Platform | Required before production distribution | Verification |
| --- | --- | --- |
| Android | Owner-controlled release signing key/keystore and approved package ID; secure upload key for Play if applicable | AAB build with release signing configured; APK signature verified with Android SDK apksigner; certificate fingerprint matches owner-approved fingerprint |
| Windows | Publisher-controlled Authenticode signing credential and trusted timestamp service | Sign the installed executable and final MSI; verify both with SignTool using the expected publisher |
| Linux | Confirm supported distribution/architecture and choose owner-controlled release/repository signing key if distributing through a signed package repository | Validate installed files on a clean supported distro and verify the published package/checksum signature if used |
| macOS | Apple Developer ID Application certificate, notarization submission credentials and protected signing key | Build for intended architecture, sign the bundle, notarize and staple; verify Gatekeeper and DMG install |
| iOS | Apple developer team, distribution certificate/provisioning or approved managed signing, registered bundle ID | Signed archive/export, TestFlight installation and actual device workflows |

Keep signing secrets in protected CI environments or an owner-controlled signing machine. Validate the signer separately from the package digest. Build from a reviewed immutable release revision; never use payment credentials in a client build. Do not attempt notarization, store submissions or paid credential enrollment until the owner supplies access. The current automated workflows produce development packages and checksums only.

## Release gate

- Complete the physical-device test matrix in [STAGING.md](mobile/STAGING.md), including actual native file dialogs, install/update, text scaling, keyboard and screen reader, slow network and no connection.
- Review production API/DB rollout and approved support/privacy/retention decisions. Ensure account recovery uses the verified sender and MFA has a separate key backup. Keep Shield integration review separate.
- Keep live payments disabled. Confirm the billing UI reports unavailable and no provider browser is opened. Actual recurring payments and merchant approval are explicitly deferred.
- Review CI at the final release SHA, approve and merge the relevant non-Shield changes only after the coordinated migration and deployment gates pass. Create a v1.0.0 tag and GitHub Release only after signed production artifacts have been independently verified. Do not attach development packages as production files.
