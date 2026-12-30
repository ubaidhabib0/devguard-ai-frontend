import importlib.util
from pathlib import Path
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("platforms", ROOT / "configure_platforms.py")
platforms = importlib.util.module_from_spec(spec)
spec.loader.exec_module(platforms)


class LauncherTest(unittest.TestCase):
    def test_generated_launcher(self):
        with tempfile.TemporaryDirectory() as tmp:
            manifest = Path(tmp) / "AndroidManifest.xml"
            manifest.write_text("<manifest><application/></manifest>", encoding="utf-8")
            for _ in range(2):
                platforms.configure_android(manifest)
            root = ET.parse(manifest)
            self.assertEqual(len(root.findall("uses-permission")), 1)
            self.assertEqual(root.find("application").get(platforms.ANDROID + "icon"), "@mipmap/ic_launcher")
            res = manifest.parent / "res"
            for density, px in zip(("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"), (48, 72, 96, 144, 192)):
                icon = (res / f"mipmap-{density}/ic_launcher.png").read_bytes()
                self.assertEqual(icon, (ROOT / f"assets/icon{px}.png").read_bytes())
                self.assertEqual(icon[16:24], px.to_bytes(4, "big") * 2)
            for api in (26, 33):
                icon = ET.parse(res / f"mipmap-anydpi-v{api}/ic_launcher.xml")
                self.assertIsNotNone(icon.find("background"))
                self.assertIsNotNone(icon.find("foreground"))
                self.assertEqual(icon.find("monochrome") is not None, api == 33)
            self.assertEqual((res / "drawable-xxxhdpi/devguard_foreground.png").read_bytes(),
                             (ROOT / "assets/foreground.png").read_bytes())
