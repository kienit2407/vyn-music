# Responsive and accessibility contract

Status: planned Flutter geometry and QA, not runtime evidence. Stable `src/ui/mobile/player_geometry.rs::split` branches on landscape and height <550; `fit` negotiates artwork and captions. `detail_dialog_geometry.rs` limits safe-body height; `mobile/src/ios_insets.rs`, `android_insets.rs`, `system_text_scale.rs` and `mobile/ios/Bridge.m:70` separately handle insets and text size. Do not assume notch equals status-bar inset or use a single scaled phone canvas for iPad.

Use available **logical constraints after safe/hinge partitioning**, not a marketed diagonal or OS label. Keep text scaling independent of display width and preserve the user's own font choice. Use LayoutBuilder / MediaQuery text scaler, padding, viewInsets and displayFeatures. Do not clamp accessibility down to avoid overflow; reflow and scroll. A vertical hinge splits panes; each pane measures itself. Fold/rotation preserves selected occurrence, playback time, search text, active tab and meaningful focus/scroll position.

| Available width (logical pixels) | Layout intent | Boundary samples |
|---|---|---|
| <360 | single column; most-used controls remain visible; detail actions wrap/move to accessible menu | 320, 359 |
| 360–479 | compact phone dock; true safe top + keyboard; full player opens without title under fill | 360, 390, 479 |
| 480–599 | roomy handset/small window; use spare width for content not oversize fonts | 480, 599 |
| 600–839 | tablet/fold, choose one or two panels from real usable width and readable controls; no content in hinge | 600, 744, 839 |
| 840–1199 | safe two-pane player, queue/related in available rail; independent scroll regions and useful tablet text width | 840, 1024, 1199 |
| ≥1200 | large landscape tablet; multi-region where useful, constrain line lengths/photo size and avoid giant empty controls | 1200, 1366 |

Base typography per plan: titles 29 phone/30–32 tablet; sections 22/22–24; song 16/16–17; artist 14/14–15; navigation 12/12–13; body 15–16 on both before accessibility scaling. App and OS zoom must not accumulate with each settings change. For oversize labels, increase row height, wrap/reorder and allow safe body scrolling; only intentional title tails may fade, never leave a cut glyph. Touch hit targets follow the platform (at least 44pt iOS/48dp Android); test actual semantics bounds and spacing.

| Surface | Required invariant across the matrix |
|---|---|
| Home/Explore horizontal rails | vertical scroll not trapped; scroll end and last item reachable; safe inside-list padding; return restores position |
| Search & recognition | first opening does not show keyboard; tap then Return searches; result and visible Close at 320 + 200%/RTL; sheet respects IME and screen reader |
| Player portrait, landscape and fold | disc/video and timeline controls never collide; hit test center + ends of slider, primary action still usable; sheet, fullscreen and PiP retain playback |
| Tabs: Song/Karaoke; Next To/Related | preserve cover and scroll; expanded available list height stops before transport rail/safe bottom; meaningful dimension changes animate |
| Album, Artist, Playlist | cover, More, Find/Sort, select/undo and 5 sort choices stay reachable; test long Vietnamese + RTL labels, 130/200% and portrait→landscape |
| Settings / popup / modal / update | no truncated labels/offscreen actions; taller text grows row; focus, back and modal dismissal sensible without hover; app update hero centered |
| Padding/insets/network banners | no double notch/status inset, keyboard jumping, banner overlaying controls, bottom dock under gesture nav; test explicit notch-free Android emulator and iPhone cutout |
| Multi-pane and fold hinge | don't put artwork/CTA on hinge. Fold and unfold mid-seek and with drawer open; use surface constraints not device identity. Split-screen resize shouldn't recreate session |
| Keyboard, TalkBack/VoiceOver, color | reading order/nav by landmarks, focus return, semantics for selected shuffle/repeat, no color-only disabled state; respect Reduce Motion, Reduce Transparency and high contrast |

Record combined axes: small Android API26 (incl ARMv7), current Android, iPhone iOS17 minimum and current, iPad mini/large portrait+landscape+split view, fold outer/open + hinge, 1.0/1.3/2.0+ text scale and RTL. Automated boundaries can use constraints and fake hinges, but cannot replace a physical hinge, system navigation or alternate-signature install test. Label unavailable hardware and do not claim a pass.
