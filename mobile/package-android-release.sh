#!/usr/bin/env bash
# Build a public, non-debuggable, optimized and unsigned ARM64 or ARMv7 APK from the
# checked-out repository. Signing is deliberately separate. No device actions.
set -Eeuo pipefail
trap 'rc=$?; printf "Android unsigned packaging failed at line %s (exit %s).\n" "$LINENO" "$rc" >&2' ERR
repo="$(pwd -P)"
mobile="$repo/mobile"
out="${1:?usage: run from repository root: build-android-release-unsigned.sh ABS_OUTPUT.apk}"
[[ "$out" == /* ]] || { echo "Output must be absolute" >&2; exit 2; }
[[ "$out" == *.apk ]] || { echo "Output must end in .apk" >&2; exit 2; }
[[ ! -e "$out" ]] || { echo "Refusing to overwrite existing output" >&2; exit 2; }
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Android SDK missing}}"
ndk="${ANDROID_NDK_HOME:-$sdk/ndk/28.2.13676358}"
case "$(uname -s)" in
  Linux) host=linux-x86_64 ;;
  Darwin) host=darwin-x86_64 ;;
  *) echo "Unsupported NDK host" >&2; exit 2 ;;
esac
tc="$ndk/toolchains/llvm/prebuilt/$host"
bt="$sdk/build-tools/36.0.0"
api="$sdk/platforms/android-36/android.jar"
# Explicit ABI; historical callers retain the default ARM64 behavior.
abi="${VYN_ANDROID_ABI:-arm64-v8a}"
case "$abi" in
  arm64-v8a)
    target=aarch64-linux-android; clang=aarch64-linux-android26-clang
    lib_triple=aarch64-linux-android; elf_machine=AArch64; elf_class=ELF64; elf_align=16384 ;;
  armeabi-v7a)
    target=armv7-linux-androideabi; clang=armv7a-linux-androideabi26-clang
    lib_triple=arm-linux-androideabi; elf_machine=ARM; elf_class=ELF32; elf_align=4096 ;;
  *) echo "Unsupported Android ABI: $abi" >&2; exit 2 ;;
esac
upper_target="$(printf '%s' "$target" | tr '[:lower:]-' '[:upper:]_')"
under_target="${target//-/_}"
[[ -f "$mobile/Cargo.toml" && -x "$tc/bin/$clang" && -f "$api" && -x "$bt/aapt2" ]]
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$mobile/target}"
env "CARGO_TARGET_${upper_target}_LINKER=$tc/bin/$clang" \
  "CC_${target}=$tc/bin/$clang" \
  "CXX_${target}=$tc/bin/$clang++" \
  "AR_${target}=$tc/bin/llvm-ar" \
  "RANLIB_${under_target}=$tc/bin/llvm-ranlib" \
  cargo build --release --locked --no-default-features --manifest-path "$mobile/Cargo.toml" --target "$target"
stage="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/vyn-android-public.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
umask 077
mkdir -p "$stage/lib/$abi" "$stage/res" "$stage/classes"
cp "$CARGO_TARGET_DIR/$target/release/libytm_mobile.so" "$stage/lib/$abi/"
cp "$tc/sysroot/usr/lib/$lib_triple/libc++_shared.so" "$stage/lib/$abi/"
cp -R "$mobile/res/." "$stage/res/"
python3 "$mobile/icon-assets.py" android "$stage/res"
python3 - "$mobile/AndroidManifest.xml" "$stage/AndroidManifest.xml" <<'PY'
from pathlib import Path
import sys
import xml.etree.ElementTree as ET
source = Path(sys.argv[1]).read_text()
old = 'android:debuggable="true"'
if source.count(old) != 1:
    raise SystemExit("Unexpected manifest debug flag; refusing release")
# The launch target must remain stable while user-selected aliases change.
# NativeActivity must have its own library name, not default to libmain.
ns = "{http://schemas.android.com/apk/res/android}"
app = ET.fromstring(source).find("application")
target = next((a for a in app.findall("activity") if a.get(ns+"name")==".PlayerActivity"), None)
launcher = next((a for a in app.findall("activity") if a.get(ns+"name")==".LauncherActivity"), None)
aliases = app.findall("activity-alias")
if target is None or not any(node.get(ns+"name")=="android.app.lib_name" and node.get(ns+"value")=="ytm_mobile" for node in target.findall("meta-data")):
    raise SystemExit("Missing stable NativeActivity library name in manifest")
if target.get(ns+"launchMode") != "singleTask" or target.get(ns+"taskAffinity") != "dev.ytmrs.mobile.player" or launcher is None or launcher.get(ns+"exported") != "false" or launcher.get(ns+"taskAffinity") != "" or not aliases:
    raise SystemExit("Missing stable singleTask player / private launcher trampoline")
for alias in aliases:
    if alias.get(ns+"targetActivity") != ".LauncherActivity":
        raise SystemExit("Launcher alias must target trampoline: "+str(alias.get(ns+"name")))
print("Stable NativeActivity and launcher trampoline verified for "+str(len(aliases))+" aliases")
Path(sys.argv[2]).write_text(source.replace(old, 'android:debuggable="false"'))
PY
"$bt/aapt2" compile --dir "$stage/res" -o "$stage/res.zip"
"$bt/aapt2" link -o "$stage/base.apk" -I "$api" --manifest "$stage/AndroidManifest.xml" "$stage/res.zip"
javac --release 8 -classpath "$api" -d "$stage/classes" "$mobile"/android/*.java
"$bt/d8" --lib "$api" --min-api 26 --output "$stage" "$stage"/classes/dev/ytmrs/mobile/*.class
(cd "$stage" && zip -q -0 -r base.apk lib && zip -q -0 base.apk classes.dex)
mkdir -p "$(dirname "$out")"
"$bt/zipalign" -P 16 -f 4 "$stage/base.apk" "$stage/aligned.apk"
if ! "$bt/zipalign" -c -P 16 4 "$stage/aligned.apk"; then
  echo 'APK ZIP alignment verification failed (16KiB shared libraries, 4-byte entries)' >&2
  exit 2
fi
badging="$("$bt/aapt2" dump badging "$stage/aligned.apk")"
read -r expected_version expected_code < <(python3 - "$stage/AndroidManifest.xml" <<'PYMETA'
import re, sys, xml.etree.ElementTree as ET
root=ET.parse(sys.argv[1]).getroot()
ns="{http://schemas.android.com/apk/res/android}"
name=root.get(ns+"versionName","")
code=root.get(ns+"versionCode","")
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+",name) or not code.isdecimal() or int(code)<=0:
    raise SystemExit("Invalid semantic release version or versionCode")
print(name,code)
PYMETA
)
if ! grep -Fq "package: name='dev.ytmrs.mobile' versionCode='$expected_code' versionName='$expected_version'" <<< "$badging"; then
  echo "APK package/version verification failed: expected dev.ytmrs.mobile $expected_version ($expected_code)" >&2
  exit 2
fi
require_badging() {
  local label="$1" pattern="$2"
  if ! grep -Eq "$pattern" <<< "$badging"; then
    printf 'APK %s verification failed (expected %s).\n' "$label" "$pattern" >&2
    exit 2
  fi
}
# Android build-tools 36 names this field minSdkVersion; older aapt versions
# call it sdkVersion. Both spellings represent the same required minimum API.
require_badging 'minimum SDK' "^(minSdkVersion|sdkVersion):'26'$"
require_badging 'target SDK' "^targetSdkVersion:'36'$"
require_badging 'native ABI' "^native-code: '$abi'[[:space:]]*$"
if grep -Fxq 'application-debuggable' <<< "$badging"; then
  echo 'Release APK marked debuggable; refusing output' >&2
  exit 2
fi
printf "APK metadata verified: expected version, minimum API26, target API36, %s, not debuggable.\n" "$abi"
# Verify native machine, ELF class and ABI-appropriate LOAD alignment.
# ZIP storage alignment remains 16KiB for both architectures.
for library in "$stage"/lib/"$abi"/*.so; do
  elf_header="$("$tc/bin/llvm-readelf" -h "$library")"
  if ! grep -Eq "Machine:[[:space:]]+$elf_machine[[:space:]]*$" <<< "$elf_header" || ! grep -Eq "Class:[[:space:]]+$elf_class[[:space:]]*$" <<< "$elf_header"; then
    echo "ELF ABI verification failed: $(basename "$library") is not $elf_class/$elf_machine" >&2
    exit 2
  fi
  "$tc/bin/llvm-readelf" -lW "$library" | python3 -c 'import sys
loads=[line.split() for line in sys.stdin if line.lstrip().startswith("LOAD ")]
if not loads or any(int(row[-1], 0) < int(sys.argv[2]) for row in loads): raise SystemExit("ELF LOAD alignment below expected: "+sys.argv[1])
print("ELF LOAD alignment verified:",sys.argv[1],sys.argv[2])' "$(basename "$library")" "$elf_align"
done
python3 - "$stage/aligned.apk" "$abi" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    names=set(z.namelist())
    abi=sys.argv[2]
    required={"AndroidManifest.xml","classes.dex",f"lib/{abi}/libytm_mobile.so",f"lib/{abi}/libc++_shared.so"}
    if not required <= names:
        raise SystemExit("APK required entries missing: "+str(sorted(required-names)))
    if {n for n in names if n.startswith("lib/") and n.endswith(".so")} != {n for n in required if n.endswith(".so")}:
        raise SystemExit("APK has missing or unexpected native-library entries")
    if any(n.lower().endswith((".p12",".jks",".keystore",".mobileprovision")) for n in names):
        raise SystemExit("Forbidden credential artifact entry in APK")
    print("APK archive entries verified")
PY
mv "$stage/aligned.apk" "$out"
printf '%s\n' "$badging" | grep -E '^(package:|minSdkVersion:|sdkVersion:|targetSdkVersion:|native-code:)'
printf 'Unsigned, non-debuggable, %s/16KiB ZIP aligned release APK: %s\n' "$abi" "$out"
