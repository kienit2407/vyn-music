# Vyn Mobile 1.1.0 — Product & Architecture Specification

This document replaces the legacy Phase 0 migration inventory (`FEATURE_PARITY.md`,
`MIGRATION_PLAN.md`, `UPSTREAM_PARITY.md`) and defines the canonical feature scope and
hard Flutter/Rust architecture rules for **Vyn Mobile 1.1.0**.

## 1. Hard Architecture Rules (Non-Negotiable)
1. **Zero Material / Cupertino UI dependencies:** `flutter_app/lib/` MUST maintain **0**
   imports of `package:flutter/material.dart` or `package:flutter/cupertino.dart`
   (`uses-material-design: false`). Every surface, button, sheet, slider, dialog, and
   nav control is a first-party Vyn widget built over `package:flutter/widgets.dart`.
2. **First-party custom icons & Liquid Glass:** All icons render via `VynIcon` /
   `VynAnimatedIcon` (see `ICON_INVENTORY.md`), with `VynGlassSurface` enforcing at most
   1 `BackdropFilter` per surface and automatic WCAG AA (`>= 4.5:1`) / High Contrast AAA
   (`>= 7.0:1`) opaque fallback.
3. **Motion & Responsive Craft:** Strictly follow `MOTION_SPEC.md` (100% OS Reduce Motion
   & `animationSpeed` compliance, 0 idle background tickers/timers) and
   `RESPONSIVE_SPEC.md` (`320×568 @2.0x` through `1366×1024`, RTL, vertical & horizontal
   foldable hinges).
4. **Single Playback Owner & Rust Core:** Shared domain, queue/shuffle/radio, storage,
   lyrics, DSP profiles, Spotify transfer/sync, SongRec fingerprinting, casting parsers,
   and link resolution live in `crates/vyn_core` + `crates/vyn_bridge`
   (`#![forbid(unsafe_code)]`; see `BRIDGE_CONTRACT.md`).
5. **Battery-First Opt-in Defaults:** Heavy visual/network/processing features
   (Visualizer, Animated Ambient Motion, Animated Video Covers, Sing Vocal Reduction,
   Smart Downloads, Podcasts Tab, Scrobbling) default to **OFF** and run **0** timers
   or rendering frames while disabled or idle.

## 2. Unified Mobile Feature Set (Merged from Desktop `aeri` + Mobile `aeri-mobile`)
- **Listening & Discovery:** Live YouTube Music Home, Explore, Search + Suggestions,
  Album / Artist / Playlist / Comments / Related, Multi-platform link detection
  (YouTube, YTM, Spotify, Apple Music, Shazam, TikTok, `vyn://`), Sort by Custom /
  Title / Duration / **Most Played (`#1590`)**, Hide Explicit & Hidden Artists/Songs,
  optional **Show Podcasts** toggle (default OFF).
- **Playback Engine & Queue:** Real OS audio output & background playback
  (Android `MediaSession` / iOS `MPNowPlayingInfoCenter`), Opus stream preservation
  (`#1635`), **Next-Track Stream Prefetch**, Queue Reorder/Remove/Undo, Repeat,
  Shuffle, Balanced Shuffle, **Smart Shuffle**, Radio, Continuous Autoplay, A–B Repeat,
  Sleep Timer (countdown & End of Track), Gapless, Crossfade, Skip Silence, Video/MV
  toggle & Native PiP.
- **Audio DSP & Sing:** 10-band ISO EQ + built-in & **AutoEq headphone presets**,
  Speed (`0.5×..2.0×`), **Transpose Pitch (`-12..+12` semitones)**, Reverb, Crossfeed,
  Mono, Balance, Night Mode, Loudness Normalization, Per-Track & Per-Output profiles,
  **Sing Vocal Reduction** (DSP center-channel attenuation `0..100%` + Lead/All vocal
  modes + SHA-256 verified UVR ONNX model manager in `<data>/sing/`).
- **Lyrics & Karaoke:** Live LRCLib + YTM + manual LRC/Enhanced-LRC, grapheme-safe
  word sweep, translation & romanization (with keep-original-script opt-outs),
  per-track & global timing offsets, **Landscape Full-Screen Lyrics**, and
  **Share Lyrics Card PNG** (1–5 selected lines exported locally via `dart:ui`).
- **Library, Downloads & Storage:** Device-local vs Account isolation, real disk
  chunked Downloads, Keep Playlist Offline, Custom Download Folder, Smart Downloads
  (opt-in), Native File Picker Local Audio Import, Portable M3U/CSV/Apple XML,
  Listening History & Stats + **Recap PNG Export**, Backup & Restore.
- **UX & Themes:** 30 bundled JSON themes + **3 Quick Looks** (`Pure Black`,
  `Material You`, `Liquid Glass`), 5 bundled fonts, 14 launcher icons, **Language Picker
  (`#132`)** with instant switching, **Mini Player horizontal swipe** (Next/Prev) &
  **Track swipe right (Play Next)**, **Fast Scrollbar (`VynFastScroll`)**,
  **Ambient Tint + Cover Melt + Dock Fade**, opt-in **Visualizer**, **Go to Playing**,
  **Quick Action Sheet** (long-press track menu), and subtle **Haptic Feedback**.
- **Connectivity & Advanced:** Google full-cookie sign-in, Spotify ⇄ YouTube Music
  Transfer/Review/Resume/Sync, LAN Casting (AirPlay, Chromecast, **DLNA `#1583`**,
  FCast), Microphone SongRec Recognition, Aeri Link LAN pairing, Last.fm / ListenBrainz
  Scrobbling, **Custom Audio Sources (BYOS)**, **HTTP/SOCKS5 Proxy & VPN Backup Stream**,
  **Animated Video Covers** (opt-in, Wi-Fi only), GitHub Releases Update Checker.

## 3. Desktop-Only & Explicitly Excluded Features (Not Applicable to Mobile)
| Feature | Source | Reason Excluded on Mobile |
|---|---|---|
| System Tray & Menu Bar Scroll Volume (`#1483`) | Desktop `aeri` | Desktop OS shell concept; N/A on Android/iOS. |
| Command Palette (`Ctrl+K`) & Global Desktop Hotkeys | Desktop `aeri` | Hardware keyboard desktop shell; N/A on phones. |
| Custom Window Titlebar / Windows Mica / Acrylic / Wayland PiP | Desktop `aeri` | Desktop window manager APIs; replaced by Liquid Glass & mobile PiP. |
| Portable `.exe`/AppImage Updater & File Manager integration | Desktop `aeri` | Mobile updates use APK/IPA release verification. |
| Jam (Listen Together relay) | Upstream | Explicitly cut by Product Owner to avoid self-hosted relay servers. |
| Discord Rich Presence (Social SDK binary) | Upstream | Requires downloading external proprietary Discord runtime binary. |
