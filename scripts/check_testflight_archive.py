"""Check Repvel's local iOS archive layout. Apple validates signing separately."""

import argparse
import plistlib
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_archive(archive):
    apps = archive / "Products/Applications"
    phone = apps / "BenchVBTPhone.app"
    watch = phone / "Watch/BenchVBT.app"
    widget = phone / "PlugIns/BenchVBTLockScreen.appex"
    require(list(apps.glob("*.app")) == [phone], "Expected only the iPhone app at the top level")
    properties = plistlib.loads((archive / "Info.plist").read_bytes()).get("ApplicationProperties", {})
    require(properties.get("ApplicationPath") == "Applications/BenchVBTPhone.app",
            "Xcode did not identify the phone as the main app")

    def info(bundle):
        return plistlib.loads((bundle / "Info.plist").read_bytes())

    main = info(phone)
    base = main["CFBundleIdentifier"]
    require(base and "$(" not in base, "Missing phone bundle identifier")
    for bundle, suffix, platform in ((phone, "", "iphoneos"), (watch, ".watchkitapp", "watchos"),
                                     (widget, ".LockScreen", "iphoneos")):
        data = info(bundle)
        require(data["CFBundleIdentifier"] == base + suffix, f"{bundle.name}: unexpected identifier")
        require(data["DTPlatformName"] == platform, f"{bundle.name}: wrong platform")
        require((bundle / data["CFBundleExecutable"]).is_file(), f"{bundle.name}: missing executable")
        for key in ("CFBundleShortVersionString", "CFBundleVersion"):
            require(data[key] and data[key] == main[key], f"{bundle.name}: mismatched {key}")
        if bundle == widget:
            require(data["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
                    "Expected a WidgetKit extension")
            continue
        require(data["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconName"] == "AppIcon",
                f"{bundle.name}: missing primary icon")
        require(data.get("NSHealthShareUsageDescription") and data.get("NSHealthUpdateUsageDescription"),
                f"{bundle.name}: missing Health usage description")
        manifest = plistlib.loads((bundle / "PrivacyInfo.xcprivacy").read_bytes())
        reasons = {item["NSPrivacyAccessedAPIType"]: item["NSPrivacyAccessedAPITypeReasons"]
                   for item in manifest["NSPrivacyAccessedAPITypes"]}
        expected = {"FileTimestamp": "C617.1", "UserDefaults": "CA92.1"}
        if bundle == watch:
            require(data["WKCompanionAppBundleIdentifier"] == base, "Watch companion mismatch")
            require(data.get("NSMotionUsageDescription"), "Missing Watch motion usage description")
            expected["SystemBootTime"] = "8FFB.1"
        for category, code in expected.items():
            require(code in reasons.get("NSPrivacyAccessedAPICategory" + category, []),
                    f"{bundle.name}: missing {category} reason {code}")
    return main["CFBundleShortVersionString"], main["CFBundleVersion"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    try:
        version, build = check_archive(parser.parse_args().archive)
    except (OSError, ValueError, KeyError, plistlib.InvalidFileException) as error:
        parser.error(str(error))
    print(f"Repvel {version} ({build}) archive structure passed. Signing and Apple review unchecked.")
