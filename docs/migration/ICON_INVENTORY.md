# Vyn icon and brand inventory

**Baseline, not new artwork:** trace the old semantics below; do not translate these outlines into look-alikes. Stable `src/theme.rs::icon` is a Lucide subset, and `src/ui/pages.rs::tab_icons` explicitly describes additional Lucide paths. In Flutter, every **app-owned** control receives an originally drawn Vyn vector, semantic label and accessible state. No Material/Cupertino/SF Symbol/Lucide glyph as the app control. Operating-system owned permission panels, notification templates and native PiP chrome are not Vyn controls. A semantic identifier here is a drawing assignment, not proof of delivery. Do not add a dependency just to get a placeholder glyph.

## Acceptance by icon

Required progression: inventory → original sketch/vector → reviewed in actual Vyn context → contrast/touch/screen reader + light/dark + RTL screenshots → both platforms. Keep pen weight, optical bounding box, stroke endings and active/disabled distinction consistent across sizes. The active shuffle, Repeat 1 and saved heart must be identifiable without relying on color alone. Use a recognition mark distinct from voice search; always-visible close on touch. Marshal states under one semantic ID unless their meaning changes. Legacy glyphs can be retained only in stable reference.

Developer must load and apply the user's **frontend-design** and **impeccable** skills before any design or UI review; keep a named screen / decision / before-after screenshot in the feature's QA record. No UI design or new assets produced during phase 0.

Separate from controls: `src/appicon.rs::{MOBILE_PRIMARY,ALL,MOBILE_RETRO}` and `mobile/src/mobile_icon.rs::catalog` are the launcher catalog. Stable iOS declares 13 alternates + primary and Android declares 14 aliases. Do not redraw or re-order those identities under the excuse of changing controls; test adaptive masks without white/square inset and preserve the saved selected ID across upgrades. Resources: `mobile/assets/`, `assets/icon/variants/` and native `mobile/res/`. Five text families (DM Sans, Figtree, Google Sans Flex, Instrument Sans, Inter) are not an icon font; preserve license notices. 30 preset JSONs in `assets/themes/presets/`; a theme's vector override is user content with its own provenance, never evidence that Vyn authored it.

## Non-font and native control review

| Surface | Existing evidence | Flutter/design disposition |
|---|---|---|
| Player/dock, record seek/hub and mini exit | `src/ui/mobile.rs`, `mobile_disc_touch.rs`, `mobile_seek_touch.rs` | original disc/control designs and recognisable gestures; don't introduce duplicate actions |
| Karaoke, lyrics recenter, translation choice | `src/ui/karaoke.rs`, `lyric_prefs.rs` | semantic timed words, recenter, alternate script and translation icons; no generic mic for recognition |
| Queue grips, next, remove/undo, same item selected | `src/ui/row_drag.rs`, `src/ui/queue.rs` | touch-visible handles, use occurrence-based semantics; drag may not trigger playback |
| Network, refresh, retry, loading | `mobile/network_banner.rs`, `mobile/pull_refresh.rs` under `src/ui` | distinct status/indicator, no extra framed toast; contrast and reduced-motion check |
| Source picker, document import, mic denial | `mobile/src/documents.rs`, `mobile/ios/Bridge.m` | app disclosure/actions use Vyn; actual picker/permission UI stays system-owned |
| Video/fullscreen/PiP | `src/ui/mini.rs`, upstream SongVideo | distinct originally drawn affordances whenever Vyn owns chrome; never show unavailable action as working |
| Account, connections, privacy and error | `src/ui/{account,integrations,dialogs}.rs` | provider original marks only with rights and semantic label; UI actions original, no implied affiliation |
| Notification artwork and monochrome icon | `mobile/android/PlaybackService.java`, `mobile/res/` | vendor-owned template layout; supply proper minimal monochrome application badge, not album art in icon slot |
| Preset overrides and procedural rendering | `src/ui/vector.rs`, `src/preset.rs::VectorIcon` | validate supplied safe shape data; maintain theme identity independently of default control geometry |

## Enumerated stable resources

Below: source declaration, old semantic name and proposed new asset ID. None of these replacement designs has been implemented/tested. Supplement this enum inventory by inspecting each procedural drawing call/site as its feature is ported; it is not a declaration of 100% icon coverage.

### Legacy icon font: semantic controls (55)

| Source | Old symbol | Proposed original asset ID | State |
|---|---|---|---|
| `src/theme.rs:1247` | `HOUSE` | `vyn.house` | Not drawn / not approved |
| `src/theme.rs:1248` | `COMPASS` | `vyn.compass` | Not drawn / not approved |
| `src/theme.rs:1249` | `LIBRARY` | `vyn.library` | Not drawn / not approved |
| `src/theme.rs:1250` | `SEARCH` | `vyn.search` | Not drawn / not approved |
| `src/theme.rs:1251` | `CHEVRON_LEFT` | `vyn.chevron-left` | Not drawn / not approved |
| `src/theme.rs:1252` | `CHEVRON_RIGHT` | `vyn.chevron-right` | Not drawn / not approved |
| `src/theme.rs:1253` | `CHEVRON_UP` | `vyn.chevron-up` | Not drawn / not approved |
| `src/theme.rs:1254` | `CHEVRON_DOWN` | `vyn.chevron-down` | Not drawn / not approved |
| `src/theme.rs:1255` | `PLAY` | `vyn.play` | Not drawn / not approved |
| `src/theme.rs:1256` | `PAUSE` | `vyn.pause` | Not drawn / not approved |
| `src/theme.rs:1257` | `SKIP_BACK` | `vyn.skip-back` | Not drawn / not approved |
| `src/theme.rs:1258` | `SKIP_FORWARD` | `vyn.skip-forward` | Not drawn / not approved |
| `src/theme.rs:1259` | `SHUFFLE` | `vyn.shuffle` | Not drawn / not approved |
| `src/theme.rs:1260` | `REPEAT` | `vyn.repeat` | Not drawn / not approved |
| `src/theme.rs:1261` | `REPEAT_1` | `vyn.repeat-1` | Not drawn / not approved |
| `src/theme.rs:1262` | `VOLUME_2` | `vyn.volume-2` | Not drawn / not approved |
| `src/theme.rs:1263` | `VOLUME_1` | `vyn.volume-1` | Not drawn / not approved |
| `src/theme.rs:1264` | `VOLUME_X` | `vyn.volume-x` | Not drawn / not approved |
| `src/theme.rs:1265` | `HEART` | `vyn.heart` | Not drawn / not approved |
| `src/theme.rs:1266` | `THUMBS_DOWN` | `vyn.thumbs-down` | Not drawn / not approved |
| `src/theme.rs:1267` | `LIST_MUSIC` | `vyn.list-music` | Not drawn / not approved |
| `src/theme.rs:1269` | `MONITOR_SPEAKER` | `vyn.monitor-speaker` | Not drawn / not approved |
| `src/theme.rs:1270` | `AIRPLAY` | `vyn.airplay` | Not drawn / not approved |
| `src/theme.rs:1271` | `CAST` | `vyn.cast` | Not drawn / not approved |
| `src/theme.rs:1272` | `MIC_VOCAL` | `vyn.mic-vocal` | Not drawn / not approved |
| `src/theme.rs:1273` | `X` | `vyn.x` | Not drawn / not approved |
| `src/theme.rs:1274` | `HISTORY` | `vyn.history` | Not drawn / not approved |
| `src/theme.rs:1275` | `TRASH_2` | `vyn.trash-2` | Not drawn / not approved |
| `src/theme.rs:1276` | `ELLIPSIS_VERTICAL` | `vyn.ellipsis-vertical` | Not drawn / not approved |
| `src/theme.rs:1277` | `LIST_PLUS` | `vyn.list-plus` | Not drawn / not approved |
| `src/theme.rs:1278` | `LIST_MINUS` | `vyn.list-minus` | Not drawn / not approved |
| `src/theme.rs:1279` | `LIST_CHECKS` | `vyn.list-checks` | Not drawn / not approved |
| `src/theme.rs:1280` | `RADIO` | `vyn.radio` | Not drawn / not approved |
| `src/theme.rs:1281` | `DISC_3` | `vyn.disc-3` | Not drawn / not approved |
| `src/theme.rs:1282` | `USER` | `vyn.user` | Not drawn / not approved |
| `src/theme.rs:1283` | `SETTINGS` | `vyn.settings` | Not drawn / not approved |
| `src/theme.rs:1284` | `LOG_OUT` | `vyn.log-out` | Not drawn / not approved |
| `src/theme.rs:1285` | `MUSIC` | `vyn.music` | Not drawn / not approved |
| `src/theme.rs:1286` | `SPARKLES` | `vyn.sparkles` | Not drawn / not approved |
| `src/theme.rs:1287` | `CHECK` | `vyn.check` | Not drawn / not approved |
| `src/theme.rs:1288` | `CIRCLE_USER` | `vyn.circle-user` | Not drawn / not approved |
| `src/theme.rs:1289` | `EXPAND` | `vyn.expand` | Not drawn / not approved |
| `src/theme.rs:1290` | `SHRINK` | `vyn.shrink` | Not drawn / not approved |
| `src/theme.rs:1291` | `UPLOAD` | `vyn.upload` | Not drawn / not approved |
| `src/theme.rs:1292` | `USERS` | `vyn.users` | Not drawn / not approved |
| `src/theme.rs:1293` | `COPY` | `vyn.copy` | Not drawn / not approved |
| `src/theme.rs:1294` | `LINK` | `vyn.link` | Not drawn / not approved |
| `src/theme.rs:1295` | `CROWN` | `vyn.crown` | Not drawn / not approved |
| `src/theme.rs:1296` | `HEADPHONES` | `vyn.headphones` | Not drawn / not approved |
| `src/theme.rs:1297` | `DOWNLOAD` | `vyn.download` | Not drawn / not approved |
| `src/theme.rs:1298` | `FOLDER_OPEN` | `vyn.folder-open` | Not drawn / not approved |
| `src/theme.rs:1299` | `PIN` | `vyn.pin` | Not drawn / not approved |
| `src/theme.rs:1300` | `PIN_OFF` | `vyn.pin-off` | Not drawn / not approved |
| `src/theme.rs:1301` | `PICTURE_IN_PICTURE` | `vyn.picture-in-picture` | Not drawn / not approved |
| `src/theme.rs:1302` | `MAXIMIZE_2` | `vyn.maximize-2` | Not drawn / not approved |

### Settings path supplement (10)

| Source | Old symbol | Proposed original asset ID | State |
|---|---|---|---|
| `src/ui/pages.rs:4285` | `SLIDERS` | `vyn.settings.sliders` | Not drawn / not approved |
| `src/ui/pages.rs:4287` | `CLAPPERBOARD` | `vyn.settings.clapperboard` | Not drawn / not approved |
| `src/ui/pages.rs:4288` | `SHIELD` | `vyn.settings.shield` | Not drawn / not approved |
| `src/ui/pages.rs:4289` | `PALETTE` | `vyn.settings.palette` | Not drawn / not approved |
| `src/ui/pages.rs:4290` | `PAINTBRUSH` | `vyn.settings.paintbrush` | Not drawn / not approved |
| `src/ui/pages.rs:4291` | `IMAGE` | `vyn.settings.image` | Not drawn / not approved |
| `src/ui/pages.rs:4292` | `GAMEPAD` | `vyn.settings.gamepad` | Not drawn / not approved |
| `src/ui/pages.rs:4293` | `KEYBOARD` | `vyn.settings.keyboard` | Not drawn / not approved |
| `src/ui/pages.rs:4294` | `WRENCH` | `vyn.settings.wrench` | Not drawn / not approved |
| `src/ui/pages.rs:4295` | `INFO` | `vyn.settings.info` | Not drawn / not approved |

### Native launcher identifiers (stable, not new controls)

Android aliases (14): `.Launcher_vyn`, `.Launcher_classic`, `.Launcher_official`, `.Launcher_smilering`, `.Launcher_gear`, `.Launcher_wave`, `.Launcher_vinyl`, `.Launcher_lyrics`, `.Launcher_duet`, `.Launcher_kawarp`, `.Launcher_fluent`, `.Launcher_retro_disc`, `.Launcher_retro_tape`, `.Launcher_retro_meter`.

iOS: primary + `classic`, `duet`, `fluent`, `gear`, `kawarp`, `lyrics`, `official`, `retro_disc`, `retro_meter`, `retro_tape`, `smilering`, `vinyl`, `wave` (13 alternate keys). Verify **actual change** on device; plist count is not a UI test.

Bundled theme file IDs (30): `ad-nextgen`, `apple-music`, `apple-music-v3`, `burn`, `clarity-theme`, `classic`, `colorful-vocals`, `darky`, `dynamic-background`, `eblp`, `expressive`, `fluent`, `glassy-blur`, `lucid`, `lyric-glow`, `material3`, `minimal`, `minimalism-music`, `modern-player`, `opacity-based-karaoke`, `recover-theme`, `spicy-for-ytm`, `spinning-record`, `spotifont`, `spotlight`, `sustain`, `thejosueps-equal-tweaks-id`, `wolfthee-theme-bytm`, `youtube-tv-theme`, `ytm-rs`.
