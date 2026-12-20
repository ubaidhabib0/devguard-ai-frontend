"""Configure generated runners for HTTPS client access; no private signing keys."""
from pathlib import Path
import plistlib
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent
ANDROID = "{http://schemas.android.com/apk/res/android}"
ET.register_namespace("android", ANDROID.removeprefix("{").removesuffix("}"))

def configure_android(path):
    tree = ET.parse(path)
    root = tree.getroot()
    if not any(node.get(ANDROID + "name") == "android.permission.INTERNET" for node in root.findall("uses-permission")):
        root.insert(0, ET.Element("uses-permission", {ANDROID + "name": "android.permission.INTERNET"}))
    app = root.find("application")
    if app is None:
        raise RuntimeError("Missing generated Android application")
    app.set(ANDROID + "label", "DevGuard AI")
    tree.write(path, encoding="utf-8", xml_declaration=True)

def configure_plist(path, updates):
    data = plistlib.loads(path.read_bytes())
    data.update(updates)
    path.write_bytes(plistlib.dumps(data))

if __name__ == "__main__":
    configure_android(ROOT / "android/app/src/main/AndroidManifest.xml")
    configure_plist(ROOT / "ios/Runner/Info.plist", {"CFBundleDisplayName": "DevGuard AI"})
    for mode in ("DebugProfile", "Release"):
        configure_plist(ROOT / f"macos/Runner/{mode}.entitlements",
                        {"com.apple.security.network.client": True,
                         "com.apple.security.files.user-selected.read-write": True})
