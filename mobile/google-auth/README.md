# Google sign-in and YouTube playlists (opt-in mobile build)
The native SDKs supply a profile and request
`https://www.googleapis.com/auth/youtube.readonly`. With consent, Vyn lists
the signed-in user's own playlists after login and loads items on selection.
The Rust client receives a short-lived access token only for the official
YouTube Data API request. It keeps results in memory and clears them on sign-out;
it never saves tokens in app settings, exchanges cookies, or signs the playback
backend in. Android keeps the profile for the process lifetime. On iOS, the SDK
can restore a previous session from Keychain without presenting consent.

Playlist edits require a separate, explicit confirmation and incremental
`https://www.googleapis.com/auth/youtube.force-ssl` grant. There is no narrower
playlist-only write scope. Vyn uses that token only for creation (private by
default), add/remove membership, rename/edit/privacy and confirmed deletion
of the signed-in user's own playlists. Denial leaves the read-only library
available. The official Data API does not promise YouTube Music smart/liked
lists or provide audio streams. Enable YouTube Data API v3 and configure BOTH
scopes in the OAuth consent screen's Data Access settings. Initial sign-in
still requests read-only access; the write scope is requested on an edit only.

Create your own Google Cloud OAuth registrations (no client secret is needed by
the app). The public source does not contain the maintainers' client IDs.
- iOS bundle `dev.ytm-rs.mobile-prototype`: create an iOS OAuth client and set
  `VYN_GOOGLE_IOS_CLIENT_ID` in your local shell before packaging. The URL scheme
  is derived from that ID.
- Android package `dev.ytmrs.mobile`: create an Android OAuth client registered
  for your signing certificate SHA fingerprint, and a Web OAuth client audience.
  Set `VYN_GOOGLE_WEB_CLIENT_ID` in your local shell before the optional Gradle build.
- Do not commit your credentials, provisioning profiles, signing keys or local
  configuration. Base builds do not require Google registrations.

## iOS
CocoaPods/Xcode, SDK dependencies, Ruby xcodeproj, Rust mobile toolchain.
```sh
mobile/google-auth/ios/build-framework.sh iphonesimulator
# After staging the Rust app, icons, storyboard and base Info.plist:
VYN_GOOGLE_FRAMEWORK=/absolute/path/to/VynGoogleIdentity.framework mobile/run-ios.sh
```
The script prints the built framework path. Simulator and device frameworks
must match their platform; for a signed phone build, build the framework with
`iphoneos` instead, and embed before signing the staged app:
```sh
python3 mobile/google-auth/ios/embed-framework.py "$app" "$framework" --sign "$identity"
# Then sign the parent app with its normal provisioning profile/entitlements.
```
The vyn:// URL, app icons and provisioning bundle remain unchanged. Base build
without VYN_GOOGLE_FRAMEWORK continues via its plain packaging path.

## Android
Install Gradle 8.14 and Java supported by AGP (JDK 17+; probe tested JDK 24).
Gradle resolves only Google Maven and Maven Central (plugin resolution also has
official Gradle Plugin Portal); dependencies are pinned in build.gradle.
```sh
VYN_GOOGLE_AUTH=1 GRADLE=/path/to/gradle mobile/run-android.sh
```
To package without install, first stage existing Rust libs and generated
resources using the normal script's stage layout, then run
`gradle -p mobile/google-auth/android -PvynStage="$stage" assembleRelease`.
Sign the unsigned release with the same existing Vyn signing key. Do not create
a new key for an already registered Android client. The base manual build
continues unchanged without VYN_GOOGLE_AUTH=1.

SDK compilation does not prove interactive Google sign-in. Test with the
original registered bundle/package, matching signing credentials, allowed
OAuth test user, and actual native consent. Do not use a differently named QA
clone to claim OAuth success. Verify avatar updates, permission denial and
retry, opening a playlist, and clearing the library on sign-out. Rebuild the
current v4 iOS framework; the embed helper refuses outdated ABI or wrong
platform. Test write behavior with a deliberately disposable private playlist
only under explicit user consent; no automatic mutation retries.
