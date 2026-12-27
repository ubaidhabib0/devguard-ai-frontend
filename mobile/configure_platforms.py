"""Configure generated runners for HTTPS client access; no private signing keys."""
from pathlib import Path
import plistlib
import shutil
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent
ANDROID = "{http://schemas.android.com/apk/res/android}"
ET.register_namespace("android", ANDROID.removeprefix("{").removesuffix("}"))

def install_launcher(res):
    assets = ROOT / "assets"
    for density, px in zip(("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"), (48, 72, 96, 144, 192)):
        folder = res / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(assets / f"icon{px}.png", folder / "ic_launcher.png")
    drawable = res / "drawable-xxxhdpi"
    drawable.mkdir(exist_ok=True)
    shutil.copyfile(assets / "foreground.png", drawable / "devguard_foreground.png")
    values = res / "values"
    values.mkdir(exist_ok=True)
    (values / "devguard.xml").write_text(
        '<resources><color name="devguard_navy">#0A1220</color></resources>', encoding="utf-8")
    for api in (26, 33):
        folder = res / f"mipmap-anydpi-v{api}"
        folder.mkdir(exist_ok=True)
        icon = ET.Element("adaptive-icon")
        ET.SubElement(icon, "background", {ANDROID + "drawable": "@color/devguard_navy"})
        ET.SubElement(icon, "foreground", {ANDROID + "drawable": "@drawable/devguard_foreground"})
        if api >= 33:
            ET.SubElement(icon, "monochrome", {ANDROID + "drawable": "@drawable/devguard_foreground"})
        ET.ElementTree(icon).write(folder / "ic_launcher.xml", encoding="utf-8", xml_declaration=True)


def configure_android(path):
    tree = ET.parse(path)
    root = tree.getroot()
    if not any(node.get(ANDROID + "name") == "android.permission.INTERNET" for node in root.findall("uses-permission")):
        root.insert(0, ET.Element("uses-permission", {ANDROID + "name": "android.permission.INTERNET"}))
    app = root.find("application")
    if app is None:
        raise RuntimeError("Missing generated Android application")
    app.set(ANDROID + "label", "DevGuard AI")
    app.set(ANDROID + "icon", "@mipmap/ic_launcher")
    install_launcher(path.parent / "res")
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
