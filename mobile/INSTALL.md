# Install DevGuard-AI — development candidates

Use only your project's [native validation runs](https://github.com/ubaidhabib0/devguard-ai-frontend/actions/workflows/devguard-native.yml).
Select a successful candidate run and download the artifact for the target OS
and the development release index. GitHub may require sign-in; CI artifacts
expire after 14 days. An earlier successful run has fewer package formats.
Do not mix packages from different commits or runs.

| Platform | Candidate packages | Distribution status |
| --- | --- | --- |
| Android | `devguard-android-development.apk`, `devguard-android-development.aab` | Debug-key signed, development only; AAB is not directly installable. |
| Windows x64 | `devguard-windows-development.msi`, `devguard-windows-development.zip` | Unsigned development package; MSI installs machine-wide and needs administrator permission. |
| Linux x64 | `devguard-linux-development.deb`, `devguard-linux-development.tar.gz` | Development build; Debian/Ubuntu package or portable bundle, not publisher-signed. |
| macOS | `devguard-macos-development.dmg`, `devguard-macos-development.zip` | Development app; no verified Developer ID or notarization. |
| iOS | `devguard-ios-unsigned-not-installable.zip` | Unsigned device app bundle, not an installable IPA. |

For the university demo use the [isolated staging packages](STAGING.md).
Check for the in-app staging banner before entering synthetic data. Both
variants show DevGuard-AI as their launcher name. If a previous Android
test build uses a different certificate, preserve local test files first.
Android requires removing that build before installing the new one.

Before use, extract the GitHub artifact and compare each package's SHA-256
with its sibling `.sha256` file and the same-run release index. On Linux:
`sha256sum -c filename.sha256`. On macOS: `shasum -a 256 -c filename.sha256`.
On Windows PowerShell: `Get-FileHash -Algorithm SHA256 filename`.
A checksum is not proof of publisher identity. Do not bypass OS security
warnings or administrator restrictions.

- Android: install the APK only on an authorized test device/emulator with
  your organization's testing policy. AAB is for a separately signed store
  release process, not sideloading.
- Windows: use the MSI's normal installer or extract the portable ZIP and
  launch `DevGuard-AI.exe` alongside its DLLs. Use only an authorized
  development system.
- Linux: on a compatible Debian/Ubuntu test system, use
  `sudo apt install ./devguard-linux-development.deb`; launch
  `ubix-devguard-ai-development`. Remove with
  `sudo apt remove ubix-devguard-ai-development`. Alternatively extract the
  tarball and launch `bundle/DevGuard-AI`.
- macOS: mount the DMG and inspect the app. A signed/notarized build is required
  for ordinary trusted distribution; use the project's Flutter development
  runner on an authorized developer machine for testing.
- iOS: use the simulator via the Flutter development runner. A configured
  Apple development team/profile is needed for a physical device; distribution
  requires signed archives and TestFlight/App Store review.

For source builds see [README](README.md). For production publication see
[release checklist](RELEASE-CHECKLIST.md).
