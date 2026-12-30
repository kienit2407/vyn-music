# Install or update Vyn

Use the files on [Vyn Releases](https://github.com/kienit2407/vyn-music/releases)
from this repository. These are public sideload packages, not App Store or
Play Store releases. Verify the supplied SHA-256 checksums before installing.

The public packages include no developer OAuth registrations, Google SDK
configuration, signing credentials, provisioning profiles, private app data,
or music files. Local listening works without an account; connected Google
library functionality is not configured in these packages.

## Updating from Vyn

Vyn has a dedicated **Settings > App update** page. It shows the installed
version, checks official GitHub release metadata, and displays release notes.
A new-version prompt may appear when Vyn returns to the foreground online.
Choose **Later** to dismiss that prompt or **Update** to continue.

On Android, Vyn verifies the release APK's checksum, package, newer version
and permanent release certificate before handing it to Android's installer.
Tap **Install** when ready; grant the system's install-from-this-app
permission if needed, then confirm in the installer. On iOS, Vyn opens its
SideStore source (or the official release page if SideStore is unavailable).
Vyn never installs an app or signs an IPA silently.

## Android (arm64)

1. Download the signed `Vyn-Android-arm64-release.apk` on a compatible device
   (Android 8.0/API 26 or newer).
2. Open the APK and follow Android's installer. If prompted, permit installation
   from that download source; disable the permission again when finished.
3. To update, download a newer release and install it over the existing
   release. Android requires the same package ID and release signing key.

The public release uses a different signing key from older development/debug
APKs. If Android rejects an in-place update because the certificates differ,
do not uninstall the old app without backing up any local data you need.
The public release key must be securely retained for future releases.

## iPhone and iPad (iOS/iPadOS 17 or newer)

`Vyn-iOS-unsigned.ipa` contains the native arm64 iPhoneOS app, without an
embedded provisioning profile or personal development signature. It is not an
App Store package and cannot be installed directly from Files. SideStore can
sign it with your Apple Account before installation. This Vyn build does not
need JIT.

1. On your computer and phone, follow SideStore's official
   [prerequisites](https://docs.sidestore.io/docs/installation/prerequisites)
   (iloader and the supported local VPN).
2. Connect your phone to the computer and follow the official
   [installation instructions](https://docs.sidestore.io/docs/installation/install).
   Use iloader to install SideStore. On current iOS, Developer Mode and the
   developer-app trust step may require a restart. Sign in yourself.
3. Enable the configured local VPN, open SideStore on Wi-Fi, and complete the
   first refresh as described in the official instructions.
4. Download `Vyn-iOS-unsigned.ipa` from Vyn Releases to Files. In SideStore,
   open My Apps, tap **+**, then select the downloaded IPA. SideStore signs
   and installs it.
5. Refresh SideStore and Vyn before the development signature expires. With a
   free Apple Account the normal refresh period is seven days, with three
   active sideloaded apps including SideStore. See the
   [official SideStore FAQ](https://docs.sidestore.io/docs/faq).

A refresh extends the signature; it does not download a newer app version.
Once a public release is available, you can also add Vyn as a SideStore source
using the stable official GitHub Releases asset URL:
`https://github.com/kienit2407/vyn-music/releases/latest/download/vyn-sidestore.json`.
Add this URL in SideStore's Sources screen; SideStore can then discover new
versions. You can still install a downloaded IPA manually. Updates use the same
account and app identity. Different signing identities may not preserve a
previous Xcode-installed copy or its data. Back up important local files first.
Do not revoke an existing signing certificate unless you understand that it
may disable apps signed with that certificate. This release is packaging-checked
but real SideStore installation and interactive Google sign-in are separate
device QA; no account support is promised after re-signing.

## Build and release maintainers

The release workflow builds only from the sanitized source in this repository,
with the pinned Rust toolchain and mobile SDKs. The Android release key is not
in the repository. Configure the repository's encrypted Actions secrets
`VYN_ANDROID_RELEASE_KEYSTORE_B64`, `VYN_ANDROID_RELEASE_STORE_PASSWORD`,
and `VYN_ANDROID_RELEASE_CERT_SHA256` before tagging a release. Keep a private
backup of the same PKCS#12 key (alias `vyn-release`) and password for all future
updates. Never commit or attach the key or password.

Before each release, update Cargo.toml/Cargo.lock and both native manifests (including optional Android Gradle version) to the same version, increasing build/versionCode monotonically. The workflow checks Android versionCode = MAJOR × 10000 + MINOR × 100 + PATCH (minor and patch 0–99); iOS bundle-build uses the equivalent dotted components (100.0 for 1.0.0) to remain within Apple's component limits.

Create and push an annotated version tag (for example `v1.0.0`) on the
reviewed main commit. GitHub Actions builds both platforms, validates the
packages, and creates the release only if both packages pass. The release
contains the APK, unsigned IPA, SHA256SUMS.txt, and the SideStore source JSON generated from the verified IPA; it does not publish a
developer profile or private SDK credentials.
