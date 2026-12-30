#!/bin/bash
# Build the Android APK, install it on the connected device or emulator, and
# launch it. Optional arguments are audio files pushed into the app library;
# relaunch the app after an import.
set -euo pipefail

mobile_dir="$(cd "$(dirname "$0")" && pwd)"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
ndk="${ANDROID_NDK_HOME:-$sdk/ndk/28.2.13676358}"
toolchain="$ndk/toolchains/llvm/prebuilt/darwin-x86_64"
build_tools="$sdk/build-tools/36.0.0"
platform="$sdk/platforms/android-36/android.jar"
adb="$sdk/platform-tools/adb"
package="dev.ytmrs.mobile"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$mobile_dir/target}"
# bash cannot export names with dashes, so these go through env on the cargo line.
# CXX and RANLIB are for the vendored OpenSSL (native-tls has no Android system lib).
env CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$toolchain/bin/aarch64-linux-android26-clang" \
    CC_aarch64-linux-android="$toolchain/bin/aarch64-linux-android26-clang" \
    CXX_aarch64-linux-android="$toolchain/bin/aarch64-linux-android26-clang++" \
    AR_aarch64-linux-android="$toolchain/bin/llvm-ar" \
    RANLIB_aarch64_linux_android="$toolchain/bin/llvm-ranlib" \
    cargo build --locked --no-default-features --manifest-path "$mobile_dir/Cargo.toml" --target aarch64-linux-android

mkdir -p "$CARGO_TARGET_DIR"
stage="$(mktemp -d "$CARGO_TARGET_DIR/android-apk.XXXXXXXX")"
mkdir -p "$stage/lib/arm64-v8a" "$stage/res"
cp "$CARGO_TARGET_DIR/aarch64-linux-android/debug/libytm_mobile.so" "$stage/lib/arm64-v8a/"
# The NDK's C++ runtime: libytm_mobile.so links against it, and the system has no copy.
cp "$ndk/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" "$stage/lib/arm64-v8a/"
cp -R "$mobile_dir/res/." "$stage/res/"
python3 "$mobile_dir/icon-assets.py" android "$stage/res"

if [ "${VYN_GOOGLE_AUTH:-0}" = 1 ]; then
    # Private development APK uses android:debuggable=true; not a Play release.
    gradle_bin="${GRADLE:-gradle}"
    "$gradle_bin" -p "$mobile_dir/google-auth/android" --no-daemon --max-workers 2 \
        -PvynStage="$stage" assembleRelease -x lintVitalRelease
    cp "$mobile_dir/google-auth/android/build/outputs/apk/release/"*-release-unsigned.apk "$stage/base.apk"
    "$build_tools/zipalign" -f 4 "$stage/base.apk" "$stage/aligned.apk"
else
    "$build_tools/aapt2" compile --dir "$stage/res" -o "$stage/res.zip"
    "$build_tools/aapt2" link -o "$stage/base.apk" -I "$platform" \
        --manifest "$mobile_dir/AndroidManifest.xml" "$stage/res.zip"
    (cd "$stage" && zip -q -0 -r base.apk lib)
    # The Activity owns OS document dialogs and forwards their results to Rust.
    mkdir -p "$stage/classes"
    javac --release 8 -classpath "$platform" -d "$stage/classes" "$mobile_dir"/android/*.java
    "$build_tools/d8" --lib "$platform" --min-api 26 --output "$stage" "$stage"/classes/dev/ytmrs/mobile/*.class
    (cd "$stage" && zip -q -0 base.apk classes.dex)
    "$build_tools/zipalign" -f 4 "$stage/base.apk" "$stage/aligned.apk"
fi

keystore="${VYN_ANDROID_DEBUG_KEYSTORE:-$mobile_dir/android/debug.keystore}"
if [ -n "${VYN_ANDROID_DEBUG_KEYSTORE:-}" ] && [ ! -f "$keystore" ]; then
    echo "The supplied private debug keystore does not exist; refusing to create or replace it." >&2
    exit 2
fi
if [ ! -f "$keystore" ]; then
    mkdir -p "$mobile_dir/android"
    keytool -genkeypair -keystore "$keystore" -storepass android -keypass android \
        -keyalg RSA -keysize 2048 \
        -alias androiddebugkey -dname "CN=Android Debug,O=Android,C=US" -validity 10000
fi
"$build_tools/apksigner" sign --ks "$keystore" --ks-pass pass:android \
    --out "$stage/ytm-mobile.apk" "$stage/aligned.apk"

"$build_tools/apksigner" verify "$stage/ytm-mobile.apk"
printf 'Android development APK: %s\n' "$stage/ytm-mobile.apk"
if [ "${VYN_PACKAGE_ONLY:-0}" = 1 ]; then exit 0; fi
"$adb" install -r "$stage/ytm-mobile.apk"
if [ "$#" -gt 0 ]; then
    for file in "$@"; do
        "$adb" push "$file" /data/local/tmp/ >/dev/null
        # adb shell re-splits quotes, so run each command as its own call.
        "$adb" shell run-as "$package" mkdir -p files/Library
        "$adb" shell run-as "$package" cp "/data/local/tmp/$(basename "$file")" files/Library/
    done
    echo "Imported $#, relaunch the app to see the library."
fi
"$adb" shell am start -n "$package/.PlayerActivity"