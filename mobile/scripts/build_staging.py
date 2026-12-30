"""Build isolated, portable development staging packages; never sign a release."""
from contextlib import nullcontext
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET

from package_candidate import ROOT, distribution_name, sha256, version

ORIGIN = "https://devguard-ai-staging.onrender.com"
DEFINES = ["--dart-define=DEVGUARD_STAGING=true",
           f"--dart-define=DEVGUARD_STAGING_ORIGIN={ORIGIN}"]
FILES = {
    "apk": "devguard-android-staging.apk",
    "linux": "devguard-linux-staging.tar.gz",
    "windows": "devguard-windows-staging.zip",
    "macos": "devguard-macos-staging.zip",
    "ios": "devguard-ios-staging-unsigned-not-installable.zip",
}
STATUS = "isolated staging development only; synthetic data; payments disabled; not production signed"


def update_once(path, pattern, replacement):
    value = path.read_text(encoding="utf-8")
    updated, count = re.subn(pattern, replacement, value, flags=re.MULTILINE)
    if count != 1:
        raise ValueError(f"Unexpected generated runner layout: {path.name}")
    path.write_text(updated, encoding="utf-8")


def rename_plist(path):
    data = plistlib.loads(path.read_bytes())
    data["CFBundleDisplayName"] = "DevGuard-AI"
    path.write_bytes(plistlib.dumps(data))


def separate_identity(root, target):
    # Change only the generated staging runner; normal artifacts and
    # production app IDs remain untouched. An existing staging runner must
    # not be silently repurposed as a normal build: use a clean checkout.
    if target == "apk":
        gradle = root / "android/app/build.gradle.kts"
        update_once(gradle, r'^(\s*applicationId\s*=\s*")com\.ubix\.ubix_devguard_ai(".*)$',
                    r'\1com.ubix.ubix_devguard_ai.staging\2')
        path = root / "android/app/src/main/AndroidManifest.xml"
        tree = ET.parse(path)
        app = tree.getroot().find("application")
        if app is None:
            raise ValueError("Missing Android application")
        ns = "http://schemas.android.com/apk/res/android"
        ET.register_namespace("android", ns)
        app.set("{" + ns + "}label", "DevGuard-AI")
        tree.write(path, encoding="utf-8", xml_declaration=True)
    elif target == "macos":
        update_once(root / "macos/Runner/Configs/AppInfo.xcconfig",
                    r'^(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)(com\.ubix\.[A-Za-z0-9_-]+)\s*$',
                    r'\1\2.staging')
        rename_plist(root / "macos/Runner/Info.plist")
    elif target == "ios":
        path = root / "ios/Runner.xcodeproj/project.pbxproj"
        value = path.read_text(encoding="utf-8")
        # Also separate generated RunnerTests IDs, leaving the Runner host path unchanged.
        updated, count = re.subn(r'(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)(com\.ubix\.[A-Za-z0-9_-]+)(\.RunnerTests)?;',
                                 lambda m: m[1]+m[2]+".staging"+(m[3] or "")+";", value)
        if count < 3:
            raise ValueError("Unexpected generated iOS bundle identifier layout")
        path.write_text(updated, encoding="utf-8")
        rename_plist(root / "ios/Runner/Info.plist")


def build(root, target):
    out = root / "dist-staging"
    if out.is_symlink() or (out.exists() and any(out.iterdir())):
        raise ValueError("Staging output must be absent or empty")
    separate_identity(root, target)
    command = ["flutter", "build", target, "--release", *DEFINES]
    if target == "ios":
        command.append("--no-codesign")
    # Never set direct desktop billing or a production signing key.
    # Flutter's Windows entrypoint is a batch file.
    if os.name == "nt":
        command[0] = "flutter.bat"
    subprocess.run(command, cwd=root, check=True)
    out.mkdir(exist_ok=True)
    path = out / FILES[target]
    if target == "apk":
        shutil.copy2(root / "build/app/outputs/flutter-apk/app-release.apk", path)
    elif target == "linux":
        bundle = root / "build/linux/x64/release/bundle"
        if not (bundle / "ubix_devguard_ai").is_file():
            raise ValueError("Missing Linux staging executable")
        with distribution_name(bundle, target):
            shutil.make_archive(str(path).removesuffix(".tar.gz"), "gztar", root_dir=bundle.parent, base_dir=bundle.name)
    elif target == "windows":
        bundle = root / "build/windows/x64/runner/Release"
        if not (bundle / "ubix_devguard_ai.exe").is_file():
            raise ValueError("Missing Windows staging executable")
        with distribution_name(bundle, target):
            shutil.make_archive(str(path).removesuffix(".zip"), "zip", root_dir=bundle)
    else:
        source = (root / "build/ios/iphoneos/Runner.app" if target == "ios" else
                  root / "build/macos/Build/Products/Release/ubix_devguard_ai.app")
        info = source / "Info.plist" if target == "ios" else source / "Contents/Info.plist"
        if not info.is_file():
            raise ValueError("Missing Apple staging app bundle")
        fields = plistlib.loads(info.read_bytes())
        if not fields.get("CFBundleIdentifier", "").endswith(".staging"):
            raise ValueError("Apple staging artifact must have a separate bundle identity")
        with (distribution_name(source.parent, target) if target == "macos" else nullcontext(source)) as app:
            subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(path)], check=True)
    if not path.is_file() or not path.stat().st_size:
        raise ValueError("Missing staging package")
    digest = sha256(path)
    (out / (path.name+".sha256")).write_text(f"{digest}  {path.name}\n", encoding="ascii")
    release, number = version(root)
    manifest = {"target":target, "version":release, "build_number":number,
                "commit":os.environ.get("GITHUB_SHA","local"),
                "origin":ORIGIN, "staging":True, "payments_disabled":True,
                "distribution_status":STATUS, "ios_installable":False if target=="ios" else None,
                "package":{"name":path.name,"sha256":digest,"bytes":path.stat().st_size}}
    (out / "staging-build-info.json").write_text(json.dumps(manifest, indent=2)+"\n", encoding="utf-8")
    verify(root, target)
    print(f"Verified staging package: {path.name}, SHA-256 {digest}")


def verify(root, target, directory=None):
    out = directory or root / "dist-staging"
    name = FILES[target]
    if out.is_symlink() or not out.is_dir() or set(p.name for p in out.iterdir()) != {
            name, name+".sha256", "staging-build-info.json"}:
        raise ValueError("Unexpected or missing staging artifact files")
    if any(p.is_symlink() or not p.is_file() for p in out.iterdir()):
        raise ValueError("Staging artifact entries must be regular files")
    release, number = version(root)
    path = out / name
    digest = sha256(path)
    expected = {"target":target,"version":release,"build_number":number,
                "commit":os.environ.get("GITHUB_SHA","local"),
                "origin":ORIGIN,"staging":True,"payments_disabled":True,
                "distribution_status":STATUS,"ios_installable":False if target=="ios" else None,
                "package":{"name":name,"sha256":digest,"bytes":path.stat().st_size}}
    if (not path.stat().st_size or json.loads((out/"staging-build-info.json").read_text(encoding="utf-8")) != expected
            or (out/(name+".sha256")).read_text(encoding="ascii") != f"{digest}  {name}\n"):
        raise ValueError("Staging package integrity or provenance mismatch")
    return expected


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=FILES)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    verify(ROOT, args.target) if args.verify else build(ROOT, args.target)
