"""Offline staging packaging regressions; no production server or credentials."""
import json
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import build_staging as staging


class StagingPackageTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.put("pubspec.yaml","version: 0.3.4+7\n")

    def put(self, path, content):
        target=self.root/path
        target.parent.mkdir(parents=True,exist_ok=True)
        target.write_bytes(content if isinstance(content,bytes) else content.encode())
        return target

    def test_android_identity_is_separate_and_fixed_origin_is_compiled(self):
        gradle=self.put("android/app/build.gradle.kts",'    applicationId = "com.ubix.ubix_devguard_ai"\n')
        manifest=self.put("android/app/src/main/AndroidManifest.xml",
          '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application android:label="DevGuard AI"/></manifest>')
        self.put("build/app/outputs/flutter-apk/app-release.apk",b"synthetic apk")
        with patch.object(staging.subprocess,"run") as build:
            staging.build(self.root,"apk")
        args=build.call_args.args[0]
        self.assertIn("--dart-define=DEVGUARD_STAGING=true",args)
        self.assertIn("--dart-define=DEVGUARD_STAGING_ORIGIN=https://devguard-ai-staging.onrender.com",args)
        self.assertNotIn("--dart-define=DEVGUARD_DIRECT_DESKTOP_BILLING=true",args)
        self.assertIn("com.ubix.ubix_devguard_ai.staging",gradle.read_text())
        self.assertIn('android:label="DevGuard-AI"', manifest.read_text())
        self.assertTrue(staging.verify(self.root,"apk")["payments_disabled"])
        with self.assertRaises(ValueError):
            staging.separate_identity(self.root,"apk")
        with self.assertRaisesRegex(ValueError,"absent or empty"):
            staging.build(self.root,"apk")

    def test_apple_bundle_identity_and_display_name(self):
        config=self.put("macos/Runner/Configs/AppInfo.xcconfig","PRODUCT_BUNDLE_IDENTIFIER = com.ubix.ubixDevguardAi\n")
        plist=self.put("macos/Runner/Info.plist",plistlib.dumps({"CFBundleName":"DevGuard AI"}))
        staging.separate_identity(self.root,"macos")
        self.assertIn("com.ubix.ubixDevguardAi.staging",config.read_text())
        self.assertEqual(plistlib.loads(plist.read_bytes())["CFBundleDisplayName"],"DevGuard-AI")
        project=self.put("ios/Runner.xcodeproj/project.pbxproj",(
            "PRODUCT_BUNDLE_IDENTIFIER = com.ubix.ubixDevguardAi;\n"
            "PRODUCT_BUNDLE_IDENTIFIER = com.ubix.ubixDevguardAi;\n"
            "PRODUCT_BUNDLE_IDENTIFIER = com.ubix.ubixDevguardAi.RunnerTests;\n"
        ))
        self.put("ios/Runner/Info.plist",plistlib.dumps({}))
        staging.separate_identity(self.root,"ios")
        self.assertIn("com.ubix.ubixDevguardAi.staging.RunnerTests;",project.read_text())
        self.assertNotIn("com.ubix.ubixDevguardAi;",project.read_text())

    def test_portable_linux_manifest_rejects_tampering_and_wrong_environment(self):
        self.put("build/linux/x64/release/bundle/ubix_devguard_ai",b"synthetic binary")
        with patch.object(staging.subprocess,"run"):
            staging.build(self.root,"linux")
        out=self.root/"dist-staging"
        info=out/"staging-build-info.json"
        original=json.loads(info.read_text())
        info.write_text(json.dumps({**original,"origin":"https://wrong.example.org"}))
        with self.assertRaisesRegex(ValueError,"provenance mismatch"):
            staging.verify(self.root,"linux")
        info.write_text(json.dumps(original))
        (out/staging.FILES["linux"]).write_bytes(b"tampered")
        with self.assertRaisesRegex(ValueError,"provenance mismatch"):
            staging.verify(self.root,"linux")
