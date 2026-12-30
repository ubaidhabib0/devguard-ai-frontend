"""Create development-only distributions; never imply publisher signing."""
from contextlib import contextmanager, nullcontext
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
STATUS = "development-only; not publisher-signed or store-approved"
TARGETS = {
    "apk": ("devguard-android-development.apk", "devguard-android-development.aab"),
    "linux": ("devguard-linux-development.tar.gz", "devguard-linux-development.deb"),
    "windows": ("devguard-windows-development.zip", "devguard-windows-development.msi"),
    "macos": ("devguard-macos-development.zip", "devguard-macos-development.dmg"),
    "ios": ("devguard-ios-unsigned-not-installable.zip",),
}


def version(root):
    match = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$",
                      (root / "pubspec.yaml").read_text(encoding="utf-8"), re.MULTILINE)
    if not match:
        raise ValueError("Expected a numeric semantic version and build number in pubspec.yaml")
    return match.group(1), int(match.group(2))


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


@contextmanager
def distribution_name(bundle, target):
    # Keep Flutter's original runner name for later native integration tests.
    suffix = {"windows": ".exe", "linux": "", "macos": ".app"}[target]
    original = bundle / ("ubix_devguard_ai" + suffix)
    named = bundle / ("DevGuard-AI" + suffix)
    if named.exists() or not original.exists():
        raise ValueError(f"Unexpected {target} runner layout")
    original.rename(named)
    try:
        yield named
    finally:
        named.rename(original)


def linux_deb(bundle, output, release, number):
    if not (bundle / "DevGuard-AI").is_file():
        raise ValueError("Linux bundle does not contain the application executable")
    with tempfile.TemporaryDirectory(prefix="devguard-deb-") as directory:
        staging = Path(directory)
        control = staging / "DEBIAN"
        control.mkdir()
        (control / "control").write_text(
            f"Package: ubix-devguard-ai-development\nVersion: {release}+{number}\n"
            "Architecture: amd64\nMaintainer: UBIX\n"
            "Depends: libgtk-3-0t64 | libgtk-3-0, libstdc++6\n"
            "Section: utils\nPriority: optional\n"
            "Description: UBIX DevGuard-AI development candidate (not publisher signed)\n",
            encoding="utf-8",
        )
        installed = staging / "opt/ubix/devguard-ai-development/bundle"
        installed.parent.mkdir(parents=True)
        shutil.copytree(bundle, installed, symlinks=True)
        launcher = staging / "usr/bin/ubix-devguard-ai-development"
        launcher.parent.mkdir(parents=True)
        launcher.write_text('#!/bin/sh\nexec /opt/ubix/devguard-ai-development/bundle/DevGuard-AI "$@"\n', encoding="utf-8")
        launcher.chmod(0o755)
        desktop = staging / "usr/share/applications/ubix-devguard-ai-development.desktop"
        desktop.parent.mkdir(parents=True)
        icon = staging / "usr/share/icons/hicolor/512x512/apps/ubix-devguard-ai-development.png"
        icon.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / "assets/linux/512.png", icon)
        desktop.write_text("[Desktop Entry]\nType=Application\nName=DevGuard-AI\n"
                           "Icon=ubix-devguard-ai-development\nExec=ubix-devguard-ai-development\nTerminal=false\nCategories=Development;\n",
                           encoding="utf-8")
        subprocess.run(["dpkg-deb", "--build", "--root-owner-group", str(staging), str(output)], check=True)
    subprocess.run(["dpkg-deb", "--info", str(output)], check=True)


def windows_msi(bundle, output, release):
    if not (bundle / "DevGuard-AI.exe").is_file():
        raise ValueError("Windows bundle does not contain the application executable")
    # GitHub Windows runners provide WiX 3.14. Use the installed toolchain,
    # never download an unchecked installer compiler from another source.
    wix = Path(os.environ.get("WIX", r"C:\Program Files (x86)\WiX Toolset v3.14")) / "bin"

    def tool(name):
        installed = shutil.which(name + ".exe") or str(wix / (name + ".exe"))
        if not Path(installed).is_file():
            raise ValueError(f"WiX 3 tool is missing: {name}")
        return installed

    with tempfile.TemporaryDirectory(prefix="devguard-msi-") as directory:
        staging = Path(directory)
        product = staging / "product.wxs"
        files = staging / "files.wxs"
        product.write_text(f'''<?xml version="1.0" encoding="utf-8"?>
<Wix xmlns="http://schemas.microsoft.com/wix/2006/wi">
  <Product Id="*" Name="DevGuard-AI" Language="1033"
           Version="{release}" Manufacturer="UBIX"
           UpgradeCode="1c76854c-9763-46d8-b413-b58fd1e14fa2">
    <Package InstallerVersion="500" Compressed="yes" InstallScope="perMachine"/>
    <Icon Id="DevGuardIcon.ico" SourceFile="{ROOT / 'assets/windows/app_icon.ico'}"/>
    <Property Id="ARPPRODUCTICON" Value="DevGuardIcon.ico"/>
    <MajorUpgrade DowngradeErrorMessage="A newer DevGuard development build is installed."/>
    <MediaTemplate EmbedCab="yes"/>
    <Directory Id="TARGETDIR" Name="SourceDir">
      <Directory Id="ProgramFiles64Folder">
        <Directory Id="UBIXFolder" Name="UBIX">
          <Directory Id="INSTALLDIR" Name="DevGuard-AI"/>
        </Directory>
      </Directory>
      <Directory Id="ProgramMenuFolder"/>
    </Directory>
    <Feature Id="MainFeature" Title="DevGuard-AI development files" Level="1">
      <ComponentGroupRef Id="DevGuardFiles"/>
    </Feature>
  </Product>
</Wix>
''', encoding="utf-8")
        subprocess.run([tool("heat"), "dir", str(bundle), "-cg", "DevGuardFiles",
                        "-dr", "INSTALLDIR", "-srd", "-sreg", "-scom", "-sfrag",
                        "-ag", "-var", "var.BundlePath", "-out", str(files)], check=True)
        # Add an advertised Start menu shortcut to the harvested executable
        # component (no additional user-profile registry key is needed).
        namespace = "http://schemas.microsoft.com/wix/2006/wi"
        ET.register_namespace("", namespace)
        harvested = ET.parse(files)
        matches = [element for element in harvested.iter(f"{{{namespace}}}File")
                   if element.get("Source", "").replace(chr(92), "/").rsplit("/", 1)[-1] == "DevGuard-AI.exe"]
        if len(matches) != 1:
            raise ValueError("Expected one harvested application executable")
        ET.SubElement(matches[0], f"{{{namespace}}}Shortcut", {
            "Id": "DevGuardShortcut", "Name": "DevGuard-AI",
            "Directory": "ProgramMenuFolder", "Advertise": "yes", "Icon": "DevGuardIcon.ico", "WorkingDirectory": "INSTALLDIR",
        })
        harvested.write(files, encoding="utf-8", xml_declaration=True)
        for source in (product, files):
            subprocess.run([tool("candle"), "-arch", "x64", f"-dBundlePath={bundle}",
                            "-out", str(source.with_suffix(".wixobj")), str(source)], check=True)
        # Light emits an adjacent WiX debug database by default. Keep all
        # linker output in the temporary staging directory and promote only
        # the validated MSI, not compiler or linker intermediate files.
        compiled = staging / output.name
        subprocess.run([tool("light"), "-out", str(compiled),
                        str(product.with_suffix(".wixobj")), str(files.with_suffix(".wixobj"))], check=True)
        with compiled.open("rb") as stream:
            if stream.read(8) != bytes.fromhex("d0cf11e0a1b11ae1"):
                raise ValueError("WiX did not produce an MSI compound document")
        shutil.copy2(compiled, output)


def mac_dmg(source, output):
    with tempfile.TemporaryDirectory(prefix="devguard-dmg-") as directory:
        staging = Path(directory) / "image"
        staging.mkdir()
        subprocess.run(["ditto", str(source), str(staging / source.name)], check=True)
        (staging / "Applications").symlink_to("/Applications")
        subprocess.run(["hdiutil", "create", "-volname", "DevGuard-AI",
                        "-srcfolder", str(staging), "-format", "UDZO", str(output)], check=True)
        subprocess.run(["hdiutil", "verify", str(output)], check=True)
        mount = Path(directory) / "mount"
        mount.mkdir()
        subprocess.run(["hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint",
                        str(mount), str(output)], check=True)
        try:
            if not (mount / source.name / "Contents" / "Info.plist").is_file():
                raise ValueError("DMG does not contain a complete application bundle")
        finally:
            subprocess.run(["hdiutil", "detach", str(mount)], check=True)


def package(root, target):
    release, number = version(root)
    out = root / "dist"
    # A stale distribution may not accidentally be associated with a new commit.
    if out.is_symlink() or (out.exists() and any(out.iterdir())):
        raise ValueError("dist must be absent or empty before packaging")
    out.mkdir(exist_ok=True)
    paths = [out / name for name in TARGETS[target]]
    if target == "apk":
        shutil.copy2(root / "build/app/outputs/flutter-apk/app-release.apk", paths[0])
        shutil.copy2(root / "build/app/outputs/bundle/release/app-release.aab", paths[1])
    elif target == "linux":
        bundle = root / "build/linux/x64/release/bundle"
        with distribution_name(bundle, target):
            shutil.make_archive(str(paths[0]).removesuffix(".tar.gz"), "gztar", root_dir=bundle.parent, base_dir=bundle.name)
            linux_deb(bundle, paths[1], release, number)
    elif target == "windows":
        bundle = root / "build/windows/x64/runner/Release"
        with distribution_name(bundle, target):
            shutil.make_archive(str(paths[0]).removesuffix(".zip"), "zip", root_dir=bundle)
            windows_msi(bundle, paths[1], release)
    else:
        source = (root / "build/ios/iphoneos/Runner.app" if target == "ios"
                  else root / "build/macos/Build/Products/Release/ubix_devguard_ai.app")
        with (distribution_name(source.parent, target) if target == "macos" else nullcontext(source)) as app:
            subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(paths[0])], check=True)
            if target == "macos":
                mac_dmg(app, paths[1])
    packages = []
    for path in paths:
        if not path.is_file() or path.is_symlink() or path.stat().st_size <= 0:
            raise ValueError(f"Missing or empty package: {path.name}")
        digest = sha256(path)
        (out / f"{path.name}.sha256").write_text(f"{digest}  {path.name}\n", encoding="ascii")
        packages.append({"name": path.name, "sha256": digest, "bytes": path.stat().st_size})
        print(f"Packaged {path.name}: {path.stat().st_size} bytes; SHA256={digest}")
    (out / "build-info.json").write_text(json.dumps({
        "target": target, "version": release, "build_number": number,
        "commit": os.environ.get("GITHUB_SHA", "local"), "packages": packages,
        "distribution_status": STATUS, "ios_installable": False if target == "ios" else None,
    }, indent=2) + "\n", encoding="utf-8")
    verify(root, target)


def verify(root, target, out=None):
    out = root / "dist" if out is None else out
    release, number = version(root)
    expected = TARGETS[target]
    entries = {"build-info.json", *expected, *(f"{name}.sha256" for name in expected)}
    if out.is_symlink() or not out.is_dir():
        raise ValueError("Unexpected or missing artifact directory")
    actual = {p.name for p in out.iterdir()}
    if actual != entries:
        raise ValueError(f"Unexpected or missing artifact files: extra={sorted(actual - entries)}, missing={sorted(entries - actual)}")
    if any(not p.is_file() or p.is_symlink() for p in out.iterdir()):
        raise ValueError("Artifact entries must be regular files")
    info = json.loads((out / "build-info.json").read_text(encoding="utf-8"))
    if (info.get("target"), info.get("version"), info.get("build_number"), info.get("commit"),
            info.get("distribution_status"), info.get("ios_installable")) != (
            target, release, number, os.environ.get("GITHUB_SHA", "local"), STATUS, False if target == "ios" else None):
        raise ValueError("Artifact metadata does not match this development build")
    packages = info.get("packages")
    if not isinstance(packages, list) or len(packages) != len(expected):
        raise ValueError("Unexpected package manifest")
    for name, entry in zip(expected, packages, strict=True):
        path = out / name
        digest = sha256(path)
        if entry != {"name": name, "sha256": digest, "bytes": path.stat().st_size} or path.stat().st_size <= 0:
            raise ValueError(f"Package manifest verification failed: {name}")
        if (out / f"{name}.sha256").read_text(encoding="ascii") != f"{digest}  {name}\n":
            raise ValueError(f"Checksum verification failed: {name}")
    print(f"Verified {target} development packages and SHA-256 metadata")
    return info


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=TARGETS)
    parser.add_argument("--verify", action="store_true", help="Rehash existing packages without rebuilding")
    args = parser.parse_args()
    (verify if args.verify else package)(ROOT, args.target)
