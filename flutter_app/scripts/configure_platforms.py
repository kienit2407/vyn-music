#!/usr/bin/env python3
"""Configures generated Flutter Android/iOS host files to enforce Vyn 1.1.0 QA constraints.

Enforces MIGRATION_PLAN.md §11.1:
- Android: isolated QA applicationId (`dev.ytmrs.mobile.flutter_qa`), minSdk=26,
  targetSdk=36, ABIs `arm64-v8a` & `armeabi-v7a`, versionCode=10100, versionName=1.1.0,
  allowBackup=false, foreground media playback permissions.
- iOS: isolated QA CFBundleIdentifier (`dev.ytm-rs.mobile-flutter-qa`),
  IPHONEOS_DEPLOYMENT_TARGET=17.0, TARGETED_DEVICE_FAMILY=1,2 (iPhone + iPad),
  CFBundleShortVersionString=1.1.0, CFBundleVersion=101.0, UIBackgroundModes=[audio],
  CADisableMinimumFrameDurationOnPhone=true.
"""

from pathlib import Path
import plistlib
import re
import sys

ROOT = Path(__file__).resolve().parent.parent


def patch_android() -> None:
    android_dir = ROOT / "android"
    if not android_dir.exists():
        raise SystemExit("flutter_app/android directory not found; run `flutter create` first")

    # Support both Kotlin DSL (build.gradle.kts) and Groovy (build.gradle).
    gradle_kts = android_dir / "app" / "build.gradle.kts"
    gradle_groovy = android_dir / "app" / "build.gradle"
    if gradle_kts.exists():
        text = gradle_kts.read_text()
        text = re.sub(
            r'applicationId\s*=\s*"[^"]+"',
            'applicationId = "dev.ytmrs.mobile.flutter_qa"',
            text,
        )
        text = re.sub(r"minSdk\s*=\s*[^\n]+", "minSdk = 26", text)
        text = re.sub(r"targetSdk\s*=\s*[^\n]+", "targetSdk = 36", text)
        text = re.sub(r"compileSdk\s*=\s*[^\n]+", "compileSdk = 36", text)
        text = re.sub(r"versionCode\s*=\s*[^\n]+", "versionCode = 10100", text)
        text = re.sub(r'versionName\s*=\s*[^\n]+', 'versionName = "1.1.0"', text)
        if "abiFilters" not in text:
            text = text.replace(
                'applicationId = "dev.ytmrs.mobile.flutter_qa"',
                'applicationId = "dev.ytmrs.mobile.flutter_qa"\n        ndk {\n            abiFilters += listOf("arm64-v8a", "armeabi-v7a")\n        }',
                1,
            )
        gradle_kts.write_text(text)
    elif gradle_groovy.exists():
        text = gradle_groovy.read_text()
        text = re.sub(
            r'applicationId\s*=?\s*["\'][^"\']+["\']',
            'applicationId = "dev.ytmrs.mobile.flutter_qa"',
            text,
        )
        text = re.sub(r"minSdk\s*=?\s*[^\n]+", "minSdk = 26", text)
        text = re.sub(r"targetSdk\s*=?\s*[^\n]+", "targetSdk = 36", text)
        text = re.sub(r"compileSdk\s*=?\s*[^\n]+", "compileSdk = 36", text)
        text = re.sub(r"versionCode\s*=?\s*[^\n]+", "versionCode = 10100", text)
        text = re.sub(r"versionName\s*=?\s*[^\n]+", 'versionName = "1.1.0"', text)
        if "abiFilters" not in text:
            text = text.replace(
                'applicationId = "dev.ytmrs.mobile.flutter_qa"',
                'applicationId = "dev.ytmrs.mobile.flutter_qa"\n        ndk {\n            abiFilters "arm64-v8a", "armeabi-v7a"\n        }',
                1,
            )
        gradle_groovy.write_text(text)
    else:
        raise SystemExit("No Android app build.gradle(.kts) found")

    manifest_path = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    manifest = manifest_path.read_text()
    required_perms = [
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "android.permission.FOREGROUND_SERVICE",
        "android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK",
    ]
    perm_block = "\n".join(
        f'    <uses-permission android:name="{p}" />'
        for p in required_perms
        if p not in manifest
    )
    if perm_block:
        manifest = manifest.replace("<application", perm_block + "\n    <application", 1)
    if 'android:allowBackup=' in manifest:
        manifest = re.sub(r'android:allowBackup="[^"]+"', 'android:allowBackup="false"', manifest)
    else:
        manifest = manifest.replace(
            "<application",
            '<application\n        android:allowBackup="false"',
            1,
        )
    manifest_path.write_text(manifest)
    print("Configured Android QA host: dev.ytmrs.mobile.flutter_qa (API 26/36, arm64-v8a + armeabi-v7a)")


def patch_ios() -> None:
    ios_dir = ROOT / "ios"
    if not ios_dir.exists():
        raise SystemExit("flutter_app/ios directory not found; run `flutter create` first")

    pbxproj = ios_dir / "Runner.xcodeproj" / "project.pbxproj"
    text = pbxproj.read_text()
    text = re.sub(
        r"PRODUCT_BUNDLE_IDENTIFIER = [^;]+;",
        "PRODUCT_BUNDLE_IDENTIFIER = dev.ytm-rs.mobile-flutter-qa;",
        text,
    )
    text = re.sub(
        r"IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;",
        "IPHONEOS_DEPLOYMENT_TARGET = 17.0;",
        text,
    )
    text = re.sub(
        r'TARGETED_DEVICE_FAMILY = [^;]+;',
        'TARGETED_DEVICE_FAMILY = "1,2";',
        text,
    )
    pbxproj.write_text(text)

    # Link prebuilt Rust staticlib (libvyn_bridge_frb.a) into Runner via Debug/Release/Profile
    # xcconfig files when present, using -force_load so Dart DynamicLibrary.process() sees FFI symbols.
    rust_lib = ios_dir / "Runner" / "libvyn_bridge_frb.a"
    if rust_lib.exists():
        for cfg_name in ("Debug.xcconfig", "Release.xcconfig", "Profile.xcconfig"):
            cfg_path = ios_dir / "Flutter" / cfg_name
            if cfg_path.exists():
                cfg_text = cfg_path.read_text()
                flag_line = 'OTHER_LDFLAGS = $(inherited) -Wl,-force_load,"$(SRCROOT)/Runner/libvyn_bridge_frb.a"'
                if "libvyn_bridge_frb.a" not in cfg_text:
                    cfg_text = cfg_text.rstrip() + "\n" + flag_line + "\n"
                    cfg_path.write_text(cfg_text)

    plist_path = ios_dir / "Runner" / "Info.plist"
    with plist_path.open("rb") as f:
        info = plistlib.load(f)
    info["CFBundleDisplayName"] = "Vyn QA"
    info["CFBundleShortVersionString"] = "1.1.0"
    info["CFBundleVersion"] = "101.0"
    info["MinimumOSVersion"] = "17.0"
    info["CADisableMinimumFrameDurationOnPhone"] = True
    bg = list(info.get("UIBackgroundModes", []))
    if "audio" not in bg:
        bg.append("audio")
    info["UIBackgroundModes"] = bg
    with plist_path.open("wb") as f:
        plistlib.dump(info, f)

    podfile = ios_dir / "Podfile"
    if podfile.exists():
        pod_text = podfile.read_text()
        pod_text = re.sub(
            r"#?\s*platform :ios,\s*'[^']+'",
            "platform :ios, '17.0'",
            pod_text,
        )
        podfile.write_text(pod_text)

    print("Configured iOS QA host: dev.ytm-rs.mobile-flutter-qa (iOS 17.0+, iPhone + iPad, background audio)")


def main() -> None:
    targets = set(sys.argv[1:]) or {"android", "ios"}
    if "android" in targets:
        patch_android()
    if "ios" in targets:
        patch_ios()


if __name__ == "__main__":
    main()
