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
    app.set(ANDROID + "label", "DevGuard-AI")
    app.set(ANDROID + "icon", "@mipmap/ic_launcher")
    install_launcher(path.parent / "res")
    tree.write(path, encoding="utf-8", xml_declaration=True)

def configure_plist(path, updates):
    data = plistlib.loads(path.read_bytes())
    data.update(updates)
    path.write_bytes(plistlib.dumps(data))

def install_apple_icons(platform):
    import json
    folder = ROOT / platform / "Runner/Assets.xcassets/AppIcon.appiconset"
    images = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))["images"]
    for item in images:
        if "filename" not in item:
            continue
        px = round(float(item["size"].split("x")[0]) * int(item["scale"].rstrip("x")))
        shutil.copyfile(ROOT / "assets" / platform / f"{px}.png", folder / item["filename"])


def configure_desktop():
    win = ROOT / "windows/runner"
    shutil.copyfile(ROOT / "assets/windows/app_icon.ico", win / "resources/app_icon.ico")
    for path in (win / "main.cpp", win / "Runner.rc"):
        text = path.read_text(encoding="utf-8")
        path.write_text(text.replace('ubix_devguard_ai', 'DevGuard-AI'), encoding="utf-8")

    source = ROOT / "linux/runner/my_application.cc"
    text = source.read_text(encoding="utf-8").replace('"ubix_devguard_ai"', '"DevGuard-AI"')
    # Resolve from the executable so a portable bundle can run from any cwd.
    marker = 'gtk_application_window_new('
    if marker not in text:
        raise RuntimeError("Unknown generated Linux window layout")
    if 'devguard_icon_path' not in text:
        end = text.index(';', text.index(marker)) + 1
        text = text[:end] + """
  g_autofree gchar* devguard_exe = g_file_read_link("/proc/self/exe", nullptr);
  if (devguard_exe != nullptr) {
    g_autofree gchar* devguard_dir = g_path_get_dirname(devguard_exe);
    g_autofree gchar* devguard_icon_path = g_build_filename(
        devguard_dir, "data", "flutter_assets", "assets", "linux.png", nullptr);
    gtk_window_set_icon_from_file(GTK_WINDOW(window), devguard_icon_path, nullptr);
  }
""" + text[end:]
    source.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    configure_android(ROOT / "android/app/src/main/AndroidManifest.xml")
    configure_desktop()
    for platform in ("ios", "macos"):
        install_apple_icons(platform)
        configure_plist(ROOT / platform / "Runner/Info.plist",
                        {"CFBundleDisplayName": "DevGuard-AI", "CFBundleName": "DevGuard-AI"})
    for mode in ("DebugProfile", "Release"):
        configure_plist(ROOT / f"macos/Runner/{mode}.entitlements",
                        {"com.apple.security.network.client": True,
                         "com.apple.security.files.user-selected.read-write": True})
