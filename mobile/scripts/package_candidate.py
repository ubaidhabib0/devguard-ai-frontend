"""Create one development package and its checksum; never imply publisher signing."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist"
target = sys.argv[1]
if target not in {"apk", "linux", "windows", "macos", "ios"}:
    raise SystemExit("Unsupported target")
OUT.mkdir(exist_ok=True)
if target == "apk":
    source = ROOT / "build/app/outputs/flutter-apk/app-release.apk"
    package = OUT / "devguard-android-development.apk"
    shutil.copy2(source, package)
elif target == "linux":
    bundle = ROOT / "build/linux/x64/release/bundle"
    package = Path(shutil.make_archive(str(OUT / "devguard-linux-development"), "gztar", root_dir=bundle.parent, base_dir=bundle.name))
elif target == "windows":
    bundle = ROOT / "build/windows/x64/runner/Release"
    package = Path(shutil.make_archive(str(OUT / "devguard-windows-development"), "zip", root_dir=bundle))
else:
    source = (ROOT / "build/ios/iphoneos/Runner.app" if target == "ios"
              else ROOT / "build/macos/Build/Products/Release/ubix_devguard_ai.app")
    label = "ios-unsigned-not-installable" if target == "ios" else "macos-development"
    package = OUT / f"devguard-{label}.zip"
    subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(source), str(package)], check=True)
if package.stat().st_size <= 0:
    raise SystemExit("Empty package")
with package.open("rb") as stream:
    digest = hashlib.file_digest(stream, "sha256").hexdigest()
(OUT / f"{package.name}.sha256").write_text(f"{digest}  {package.name}\n", encoding="ascii")
(OUT / "build-info.json").write_text(json.dumps({
    "target": target,
    "version": "0.3.0",
    "commit": os.environ.get("GITHUB_SHA", "local"),
    "artifact": package.name,
    "sha256": digest,
    "distribution_status": "development-only; not publisher-signed or store-approved",
    "ios_installable": False if target == "ios" else None,
}, indent=2) + "\n", encoding="utf-8")
print(f"Packaged {package.name}: {package.stat().st_size} bytes; SHA256={digest}")
