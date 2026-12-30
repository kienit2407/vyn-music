<div align="center">
  <img src="mobile/assets/vyn.png" alt="Vyn app icon" width="108">
  <h1>Vyn</h1>
  <p><strong>Your music, in your element.</strong></p>
  <p>A native music player for iOS and Android, built in Rust.</p>
  <p>
    <a href="https://github.com/kienit2407/vyn-music/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/kienit2407/vyn-music?style=flat-square&amp;color=c97d9e"></a>
    <a href="https://github.com/kienit2407/vyn-music/stargazers"><img alt="GitHub stars" src="https://img.shields.io/github/stars/kienit2407/vyn-music?style=flat-square&amp;color=c97d9e"></a>
    <a href="https://github.com/kienit2407/vyn-music/releases"><img alt="Release downloads" src="https://img.shields.io/github/downloads/kienit2407/vyn-music/total?style=flat-square&amp;color=c97d9e"></a>
    <img alt="Platforms: iOS and Android" src="https://img.shields.io/badge/platform-iOS%20%7C%20Android-36313d?style=flat-square">
    <a href="LICENSE"><img alt="License: GPL-3.0-only" src="https://img.shields.io/badge/license-GPL--3.0--only-36313d?style=flat-square"></a>
  </p>
  <p><a href="https://kienit2407.github.io/vyn-music/">Website</a> · <a href="https://github.com/kienit2407/vyn-music/releases">Download</a> · <a href="#features">Features</a> · <a href="#installation">Installation</a> · <a href="#building-from-source">Build from source</a> · <a href="https://github.com/kienit2407/vyn-music/issues">Issues</a></p>
</div>

<p align="center">
  <img src="docs/readme/hero.jpg" alt="Vyn's rotating disc player, timed synthetic karaoke lines and Up next queue, captured in an iOS simulator" width="100%">
</p>

## Why Vyn?

A phone-first player, drawn natively with Rust, egui and wgpu. Swipe between the record and karaoke, make the interface your own, and keep listening from the mini-player. No browser shell for the app UI, and **no ads added by Vyn**. External services may have their own advertising and access requirements. Vyn opens on iOS when ready, without a fixed splash-screen delay. A measured developer iOS Release app bundle was about 63 MB; the public package is built separately, and personal music, cache and other app data are not included.

## Features

**Listening**
- Rotating disc artwork, swipeable Karaoke, a compact mini-player and queue controls.
- Shuffle modes, repeat, playback speed, equalizer and per-song sound settings.
- Import your own authorized MP3, AAC or Opus audio; local listening, history and recent searches.
- Timed lyrics from compatible sources or your own LRC/text files.

**Make it yours**
- Preset themes, artwork-based colors, alternative app icons and adjustable UI scale.
- Listening recap and shareable statistics for locally recorded listening.
- A dedicated app-update screen with GitHub release metadata and native Android/SideStore handoff.

<p align="center">
  <img src="docs/readme/features.jpg" alt="Vyn's local library with synthetic tracks, equalizer settings and listening recap in an iOS simulator" width="100%">
</p>
<p align="center"><sub>Actual simulator screenshots from earlier Vyn QA builds using synthetic audio, lyrics and listening data. The released interface may differ.</sub></p>

## Installation

<p align="center">
  <a href="https://github.com/kienit2407/vyn-music/releases"><img alt="Download Vyn from GitHub Releases" src="https://img.shields.io/badge/GitHub-Download%20Vyn-c97d9e?style=for-the-badge&amp;logo=github&amp;logoColor=white"></a>
  <a href="docs/install.md"><img alt="Installation and update guide" src="https://img.shields.io/badge/Install%20%26%20update-Guide-36313d?style=for-the-badge"></a>
</p>

- **Android 8+ (arm64):** download the signed APK when a public release is available, verify its checksum and follow Android's installer.
- **iOS/iPadOS 17+:** download the unsigned IPA, sign and install it with SideStore. See the [SideStore steps and refresh guidance](docs/install.md#iphone-and-ipad-iosipados-17-or-newer).

The packages are sideload releases, not App Store or Play Store releases. Follow the [complete installation and update guide](docs/install.md), including signing and data-preservation notes before replacing a development build.

> [!NOTE]
> Local listening works without an account. Public packages do not include a configured Google OAuth registration. Optional Google sign-in and playlist metadata require your own official SDK registration, consent and verification. Desktop Link compatibility still needs end-to-end QA; it does not silently transfer audio or synchronize data.

## Building from source

<details>
<summary><strong>Developer setup, native builds, signing and source notes</strong></summary>

### Build layout

- `mobile/Cargo.toml`, `mobile/Cargo.lock`: independent mobile crate
- `src/`, `assets/`, `locales/`, `vendor/`: shared Rust source/assets copied
  into this repository; no desktop Cargo project or desktop installers
- `mobile/`: native UI/platform glue, icon packs, localization, SDK wrappers,
  and platform-specific packaging scripts
- `site/badge/`: icon badges embedded by the shared UI; not a website build

Use Git on a filesystem that preserves the four relative symlinks in
`mobile/src/`. Cargo regenerates their sibling wrapper .rs files. The
repository is intentionally not a desktop workspace.

### Prerequisites

Rust toolchain supporting edition 2024 and the applicable Rust targets.
On macOS, Xcode with the iOS simulator/device SDKs; for Android, Android Studio,
SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, Java tools and (optional Google SDK)
Gradle 8.14. Use Python 3 for icon/assets packaging and CocoaPods/Ruby xcodeproj
for the optional official iOS Google SDK.

```sh
rustup target add aarch64-apple-ios-sim aarch64-apple-ios aarch64-linux-android
cargo metadata --locked --no-deps --manifest-path mobile/Cargo.toml
```

### iOS simulator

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

### Android development APK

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

### Identity and privacy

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

### Source distribution and test fixtures

The source tree contains the mobile code and build scripts, not the deployable
website (which lives on `gh-pages`), developer signing files, app data,
credentials, private QA logs or generated build outputs. The optional theme
preview JPEGs and three old audio/lyrics test fixtures are intentionally not
included pending a separate rights review. The preset definitions and
rendering code are included; absent theme cover art is handled as an optional
preview. The specific fixture-dependent tests are not runnable from this
snapshot without rights-cleared replacements. A normal app build does not
require them. Use synthetic or properly authorized material for test fixtures.

</details>

## License and upstream credit

Vyn is a modified mobile project derived from
[Aeri (formerly ytm-rs)](https://github.com/grapedjuice/aeri). This source is
licensed under [GPL-3.0-only](LICENSE). Original copyright, license notices
and upstream acknowledgments remain in the source and
[UPSTREAM_README.md](UPSTREAM_README.md). Vendored dependencies, fonts and
third-party assets retain their respective notices and licenses. This mobile
distribution is independent of the original desktop application and is not
affiliated with Google or YouTube.

[Privacy policy](https://kienit2407.github.io/vyn-music/privacy/) · [Terms of service](https://kienit2407.github.io/vyn-music/terms/)

## Star History

<a href="https://www.star-history.com/?repos=kienit2407%2Fvyn-music&amp;type=date&amp;legend=bottom-right">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=kienit2407/vyn-music&amp;type=date&amp;theme=dark&amp;legend=bottom-right">
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=kienit2407/vyn-music&amp;type=date&amp;legend=bottom-right">
    <img alt="Vyn GitHub Star History chart" src="https://api.star-history.com/chart?repos=kienit2407/vyn-music&amp;type=date&amp;legend=bottom-right">
  </picture>
</a>

<sub>Live chart from Star History; a new repository may not have enough star history to display yet.</sub>
