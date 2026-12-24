"""Packaging and integrity checks using synthetic files, not compiled applications."""
import importlib.util
import json
import os
import sys
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("candidate", Path(__file__).resolve().parents[1] / "package_candidate.py")
candidate = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(candidate)
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from verify_release_set import verify_set


class CandidateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "pubspec.yaml").write_text("name: fixture\nversion: 0.3.0+3\n", encoding="utf-8")

    def put(self, relative, content=b"synthetic fixture"):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        return path

    def test_android_packages_metadata_and_tamper_detection(self):
        self.put("build/app/outputs/flutter-apk/app-release.apk")
        self.put("build/app/outputs/bundle/release/app-release.aab")
        candidate.package(self.root, "apk")
        output = self.root / "dist"
        info = json.loads((output / "build-info.json").read_text())
        self.assertEqual(info["version"], "0.3.0")
        self.assertEqual(info["build_number"], 3)
        self.assertEqual([item["name"] for item in info["packages"]], list(candidate.TARGETS["apk"]))
        with self.assertRaisesRegex(ValueError, "absent or empty"):
            candidate.package(self.root, "apk")
        artifact = output / candidate.TARGETS["apk"][0]
        artifact.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "manifest verification failed"):
            candidate.verify(self.root, "apk")

    def test_rejects_unexpected_file_and_incorrect_checksum(self):
        self.put("build/windows/x64/runner/Release/ubix_devguard_ai.exe")
        # The actual WiX toolchain and installer are checked on Windows CI.
        with patch.object(candidate, "windows_msi", side_effect=lambda _bundle, output, _release: output.write_bytes(b"synthetic MSI fixture")):
            candidate.package(self.root, "windows")
        extra = self.root / "dist/unexpected.txt"
        extra.write_text("not part of the manifest")
        with self.assertRaisesRegex(ValueError, "Unexpected or missing"):
            candidate.verify(self.root, "windows")
        extra.unlink()
        checksum = self.root / "dist/devguard-windows-development.zip.sha256"
        checksum.write_text("wrong checksum")
        with self.assertRaisesRegex(ValueError, "Checksum verification failed"):
            candidate.verify(self.root, "windows")

    def test_wix_sidecars_stay_out_of_distributable_artifacts(self):
        self.put("build/windows/x64/runner/Release/ubix_devguard_ai.exe")
        executables = {}
        for name in ("heat", "candle", "light"):
            executables[name + ".exe"] = str(self.put("tools/" + name + ".exe"))
        linker_outputs = []

        def run(args, *, check):
            self.assertTrue(check)
            tool = Path(args[0]).stem
            output = Path(args[args.index("-out") + 1])
            if tool == "heat":
                output.write_text(
                    '<Wix xmlns="http://schemas.microsoft.com/wix/2006/wi">'
                    '<Fragment><File Source="$(var.BundlePath)/ubix_devguard_ai.exe"/>'
                    '</Fragment></Wix>', encoding="utf-8")
            elif tool == "light":
                output.write_bytes(bytes.fromhex("d0cf11e0a1b11ae1") + b"fixture")
                sidecar = output.with_suffix(".wixpdb")
                sidecar.write_bytes(b"debug database fixture")
                linker_outputs.append(sidecar)

        with patch.object(candidate.shutil, "which", side_effect=executables.get), patch.object(candidate.subprocess, "run", side_effect=run):
            candidate.package(self.root, "windows")
        candidate.verify(self.root, "windows")
        self.assertEqual(len(linker_outputs), 1)
        self.assertFalse(linker_outputs[0].exists())
        self.assertFalse(any((self.root / "dist").glob("*.wixpdb")))

    def test_complete_release_index_and_wrong_revision_detection(self):
        root = self.root / "artifacts"
        root.mkdir()
        for target, names in candidate.TARGETS.items():
            folder = root / f"devguard-{target}-development"
            folder.mkdir()
            packages = []
            for name in names:
                artifact = folder / name
                artifact.write_bytes(b"synthetic package")
                digest = candidate.sha256(artifact)
                (folder / f"{name}.sha256").write_text(f"{digest}  {name}\n")
                packages.append({"name": name, "sha256": digest, "bytes": artifact.stat().st_size})
            (folder / "build-info.json").write_text(json.dumps({
                "target": target, "version": "0.3.0", "build_number": 3,
                "commit": os.environ.get("GITHUB_SHA", "local"),
                "distribution_status": candidate.STATUS,
                "ios_installable": False if target == "ios" else None, "packages": packages,
            }))
        index = self.root / "index.json"
        verify_set(self.root, root, index)
        self.assertEqual(len(json.loads(index.read_text())["packages"]), 9)
        linux_manifest = root / "devguard-linux-development/build-info.json"
        manifest = json.loads(linux_manifest.read_text())
        manifest["commit"] = "wrong-revision"
        linux_manifest.write_text(json.dumps(manifest))
        with self.assertRaisesRegex(ValueError, "metadata does not match"):
            verify_set(self.root, root, index)

    @unittest.skipUnless(shutil.which("dpkg-deb"), "dpkg-deb required to verify Debian packaging")
    def test_linux_deb_contains_launcher_and_bundle(self):
        binary = self.put("build/linux/x64/release/bundle/ubix_devguard_ai")
        binary.chmod(0o755)
        self.put("build/linux/x64/release/bundle/data/flutter_assets/fixture.txt")
        candidate.package(self.root, "linux")
        deb = self.root / "dist/devguard-linux-development.deb"
        package = subprocess.check_output(["dpkg-deb", "--field", str(deb), "Package"], text=True).strip()
        self.assertEqual(package, "ubix-devguard-ai-development")
        result = subprocess.check_output(["dpkg-deb", "--contents", str(deb)], text=True)
        self.assertIn("./usr/bin/ubix-devguard-ai-development", result)
        self.assertIn("./opt/ubix/devguard-ai-development/bundle/ubix_devguard_ai", result)
        candidate.verify(self.root, "linux")


if __name__ == "__main__":
    unittest.main()
