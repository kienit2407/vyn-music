# Vyn

**Music, in your element.**

A native, Rust-powered music player for iOS and Android. Open directly into
your music, watch your artwork turn with the record and follow synchronized
lyrics with a phone-first player.

[Website](https://kienit2407.github.io/vyn-music/) · [Updates](https://github.com/kienit2407/vyn-music) · [Releases](https://github.com/kienit2407/vyn-music/releases) · [Privacy](https://kienit2407.github.io/vyn-music/privacy/) · [Terms](https://kienit2407.github.io/vyn-music/terms/)

## Why Vyn?

- **Fast native startup.** The app opens when ready, without a fixed
  splash-screen waiting period.
- **No ads added by Vyn.** External services may have their own advertising
  and access requirements.
- **Approximately 63 MB on iOS.** A measured developer iOS Release app bundle was
  around 63 MB; the public package is built separately, and personal music,
  cache and other app data are not included.
  Android package size differs.
- **Native rendering and audio.** Rust, egui and wgpu, with native iOS and
  Android integration; not a browser shell for the app UI.

## Features

| | |
| --- | --- |
| Song and Karaoke | Rotating artwork, swipeable player tabs, timed lyrics and a floating mini-player. |
| Your music | Import audio that you own or are authorized to use, listen locally and keep collections separate. |
| Personal library | Local playlists, recently played songs, recent searches and playlist Find/Sort. |
| Playback | Queue controls, shuffle modes, repeat, playback speed and sound effects. |
| Timed lyrics | Import your own LRC or text files and save manually selected lyrics on your device. |
| Personalization | Preset themes, artwork-based colors, launcher icons and a community theme catalog. |
| Listening insights | Local listening history and recap. |
| Updates | Dedicated update settings, official GitHub release metadata, verified Android installer handoff and SideStore on iOS. |

## Development status

Vyn is an early public mobile sideload release, version 1.0.0. Download packages from [Releases](https://github.com/kienit2407/vyn-music/releases) when available; see the [installation and update guide](docs/install.md). Optional Google sign-in and playlist metadata
depend on official SDK registration, consent and verification; you must
configure your own OAuth client. The desktop Link client supports manual
authenticated LAN pairing, status, pause and volume controls; compatibility
with a real desktop host still needs end-to-end QA. It does not silently
synchronize user data or transfer audio.

## Build layout

- `mobile/Cargo.toml`, `mobile/Cargo.lock`: independent mobile crate
- `src/`, `assets/`, `locales/`, `vendor/`: shared Rust source/assets copied
  into this repository; no desktop Cargo project or desktop installers
- `mobile/`: native UI/platform glue, icon packs, localization, SDK wrappers,
  and platform-specific packaging scripts
- `site/badge/`: icon badges embedded by the shared UI; not a website build

Use Git on a filesystem that preserves the four relative symlinks in
`mobile/src/`. Cargo regenerates their sibling wrapper .rs files. The
repository is intentionally not a desktop workspace.

## Prerequisites

Rust toolchain supporting edition 2024 and the applicable Rust targets.
On macOS, Xcode with the iOS simulator/device SDKs; for Android, Android Studio,
SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, Java tools and (optional Google SDK)
Gradle 8.14. Use Python 3 for icon/assets packaging and CocoaPods/Ruby xcodeproj
for the optional official iOS Google SDK.

```sh
rustup target add aarch64-apple-ios-sim aarch64-apple-ios aarch64-linux-android
cargo metadata --locked --no-deps --manifest-path mobile/Cargo.toml
```

## iOS simulator

Build and sign a simulator app without installing it:

```sh
VYN_PACKAGE_ONLY=1 mobile/run-ios.sh
```

To include the current official native Google SDK, build the matching framework
first and set your own public iOS OAuth client ID (no client secret required):

```sh
# Set VYN_GOOGLE_IOS_CLIENT_ID in your local shell first.
mobile/google-auth/ios/build-framework.sh iphonesimulator
VYN_GOOGLE_FRAMEWORK="$PWD/mobile/target/google-auth-iphonesimulator/derived/Build/Products/Release-iphonesimulator/VynGoogleIdentity.framework" VYN_PACKAGE_ONLY=1 mobile/run-ios.sh
```

Remove `VYN_PACKAGE_ONLY=1` only if you want the script to update and launch
Vyn on an authorized booted simulator. Specify `YTM_SIMULATOR_DEVICE` to select
the intended simulator.

For an iPhone device, obtain a valid Apple Development signing identity and
development provisioning profile for the **existing** bundle identifier and
the authorized device. Keep them private and outside this repository.
Optional official SDK: build the framework using `iphoneos` instead of
`iphonesimulator`. Provide its path using `VYN_GOOGLE_FRAMEWORK`. Then:

```sh
mobile/package-ios-device.sh /private/path/profile.mobileprovision DEVELOPMENT_CERT_SHA1 DEVICE_UDID
```

This script verifies the profile, matching identity, expiration, bundle and
device; it packages/signs only, without provisioning accounts or installing
the app.

## Android development APK

```sh
VYN_PACKAGE_ONLY=1 mobile/run-android.sh
# Include optional official Google Credential Manager SDK after setting
# VYN_GOOGLE_WEB_CLIENT_ID in your local shell:
VYN_GOOGLE_AUTH=1 VYN_PACKAGE_ONLY=1 mobile/run-android.sh
```

The script prints the signed test APK path. Your registered Android OAuth client must match your signing certificate; point
`VYN_ANDROID_DEBUG_KEYSTORE` at your own existing private debug keystore
outside this repository. Do not copy, upload or commit a signing key. A new
local debug key will have a different SHA-1 and needs corresponding official
Google Cloud client registration; it cannot update an already installed APK
signed with another key. The APK is a private development/debug artifact,
not a production Play Store release. Omit package-only only to deliberately
update a connected authorized Android device.

## Identity and privacy

The project uses iOS bundle `dev.ytm-rs.mobile-prototype` and Android
package `dev.ytmrs.mobile` to keep existing registrations and app data
working. The optional Google adapter (currently v4) uses native SDKs and
consented YouTube Data API calls; public client IDs are identifiers, not
client secrets. Supply your own registrations: set
`VYN_GOOGLE_IOS_CLIENT_ID` (iOS client) and
`VYN_GOOGLE_WEB_CLIENT_ID` (Android Web audience) in your local shell.
Base builds without the optional SDK need neither variable. See [Google integration notes](mobile/google-auth/README.md).
Playlist writes require separate consent and explicit confirmation. The
separate app source does not include user sessions, music libraries, logs,
credentials, keystores, provisioning profiles, generated build outputs, or
private local QA reports. Any account/API credentials and uploaded branding
remain separately controlled by the owner.

## Source distribution and test fixtures

The source tree contains the mobile code and build scripts, not the deployable
website (which lives on `gh-pages`), developer signing files, app data,
credentials, private QA logs or generated build outputs. The optional theme
preview JPEGs and three old audio/lyrics test fixtures are intentionally not
included pending a separate rights review. The preset definitions and
rendering code are included; absent theme cover art is handled as an optional
preview. The specific fixture-dependent tests are not runnable from this
snapshot without rights-cleared replacements. A normal app build does not
require them. Use synthetic or properly authorized material for test fixtures.

## License and upstream credit

Vyn is a modified mobile project derived from
[Aeri (formerly ytm-rs)](https://github.com/grapedjuice/aeri). This source is
licensed under [GPL-3.0-only](LICENSE). Original copyright, license notices
and upstream acknowledgments remain in the source and
[UPSTREAM_README.md](UPSTREAM_README.md). Vendored dependencies, fonts and
third-party assets retain their respective notices and licenses. This mobile
distribution is independent of the original desktop application and is not
affiliated with Google or YouTube.

