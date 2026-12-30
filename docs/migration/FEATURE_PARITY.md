# Feature parity register · Vyn 1.1.0

Source frozen at local tag v1.0.3, commit `c4d2b3235a829e02ae1ecddc76b78ca999632435`. This is a traceability register, **not** a claim of feature completion. There is no Flutter host in this tag. Android and iOS columns track **1.1.0** separately. Source presence means an enum/module was found, not that an action was reachable on either old phone. Treat a dash as unknown, never as passed. Capture a source decision, positive test, negative test, device/OS and evidence reference before upgrading a row.

## Source-to-product map

| Surface / meaningful user behavior | Evidence in stable tree | Migration acceptance (independently on Android / iOS) | Android | iOS |
|---|---|---|---|---|
| Home and Listen Again | `src/ui/pages.rs`, `mobile_listening_history.rs`, `src/backend.rs` | preserve ordered shelves, optional chip, paging and restore spot; no duplicate plays on reopen | Not ported | Not ported |
| Explore, Mood and New Releases | `src/ui/pages.rs`; ExploreCharts/Mood | change chart country; cancel obsolete country/page request; offline visible state | Not ported | Not ported |
| Search / recognized history | `src/ui/mobile/search.rs`, `mobile_search_history.rs`, `src/ui/recognize.rs` | keyboard on tap only, Return submits, history delete confirm, 320-wide recognized result never overflows; close always tappable | Not ported | Not ported |
| Artist, album and release details | `src/ui/pages.rs`, `collections.rs` / ArtistReleases | route return and long names/action menus at 200% text; selection never plays | Not ported | Not ported |
| Playlist detail/mutation | `src/ui/collections.rs`, `src/ui/actions.rs` | find/sort/selection, reorder and undo by occurrence, refuse unauthorized modification | Not ported | Not ported |
| Library/save/like/guest identity | LibTab; `src/ui/mobile_local_library.rs`, `offline_playlists.rs` | separate device-only saves from account writes; distinguish guest and private account; no silent upload, merge or deletion | Not ported | Not ported |
| Device Library, Downloads, Cached, Recap | `src/ui/mobile/device_library.rs`, `recap_png.rs`, `src/downloads/local_import.rs`, `src/mobile_audio_cache.rs` | authorized picked local file plays offline, duplicate not counted twice, missing file reported; cache eviction never deletes imports; recap export uses owned art | Not ported | Not ported |
| Player, slider and media controls | `src/ui/playback.rs`, `mobile_seek_touch.rs`, `src/audio.rs` | tap/hold/relative drag, repeat, restored position and one audible stream; lock/background media keys work after UI disappears | Not ported | Not ported |
| Next To / Up Next + radio | `src/ui/queue.rs`, `shuffle.rs`, `mobile_radio.rs` | keep current song and explicit order; shuffle eligible tail incl Radio where legal; preserve user pins and duplicate occurrences; validate Prev/Next/Remove/Undo | Not ported | Not ported |
| Related/Comments | `src/ui/related.rs`, `comments.rs`, `src/backend.rs` | allow vertical gesture across horizontal shelves, preserve tab/offset/cover, account errors visible | Not ported | Not ported |
| Now Playing, karaoke, manual lyrics | `src/ui/nowplaying.rs`, `karaoke.rs`, `dialogs.rs`, `src/lyrics_cache.rs` | Song/Karaoke tabs unchanged; authorized imported timed text, offset and return-to-current on same clock; missing lyrics not fake text | Not ported | Not ported |
| Video, fullscreen, native PiP | `src/video.rs`; mobile hides Videos settings; see upstream | separate Disc/Video toggle in Song, feature gated; local authorized clip, fullscreen→PiP→app, no duplicated audio; not a pre-existing native PiP claim | Not ported | Not ported |
| Audio quality / effects / per-song | `src/audio.rs`, `src/ui/mobile_song_sound.rs`, `src/mobile_audio_details.rs` | seek & switch with EQ on/off; disclose only actual format; settings survive restart; missing output unmasks failure | Not ported | Not ported |
| Recognition, permissions and repeats | `mobile/src/microphone.rs`, `mobile/ios/Bridge.m`, `src/ui/recognize.rs` | fresh grant/deny, return from OS Settings, cancel, three attempts; mic/route restored and original playback unchanged; synthetic/authorized source | Not ported | Not ported |
| Themes/launcher/fonts | `assets/themes/presets`, `src/preset.rs`, `src/appicon.rs`, `mobile/src/mobile_icon.rs` | all names and identities persist; change launcher or roll back on failure. Use original custom control redesign, not third-party icon font | Not ported | Not ported |
| Network/refresh/offline | `src/ui/mobile/{network_banner,pull_refresh}.rs`, `mobile/src/network_path.rs` | banner pushes content then recovers; legitimate offline/file plays; attempted network skip explains without losing current track; retry on service failure, no refresh toast | Not ported | Not ported |
| Settings, updates and sideload | `src/ui/mobile_update_ui.rs`, `mobile/src/mobile_update.rs`, `mobile/android/AndroidUpdate.java` | dismiss once, manual check still works; stable/pre-release and ABI validated; label store vs sideload truthfully; no downgrade | Not ported | Not ported |
| Transfer, Link, Jam, guests | `src/ui/{transfer,jam,mobile_link}.rs`, `mobile/src/link_vault.rs` | only entitled/authenticated actions; pairing cancel/forget and stale/disconnected state; no unapproved upstream service/credential | Not ported | Not ported |
| Platform lifecycle | `mobile/android/{PlayerActivity,PlaybackService}.java`, `mobile/ios/Bridge.m`, `src/ui/responses.rs` | background and interruption, swipe away vs Home, process kill/restore, media art/title revision and controls; no UI pump requirement | Not ported | Not ported |
| App data upgrade | `src/ui/playback.rs`, `mobile/vendor/eframe`, `src/downloads.rs` | actual signed N→N+1 with consented synthetic data and documented rollback; never overwrite user data by default | Not ported | Not ported |

The flow called “Karaoke” in the mobile product is not the entirety of `NpTab`. Neither `LibTab::Podcasts` nor a desktop mini-window enum is evidence of a visible phone feature. Track platform omissions explicitly below. More upstream/mobile-exclusive scope and service gates: [upstream register](UPSTREAM_PARITY.md). In particular, the stable guest-account behavior must not be silently changed; separately opt-in guest libraries required by the approved plan get distinct identity, export and user-triggered promotion.

## Variant-level admission checklist

Generated by enumerating top-level variants at their declaration in the pinned files (no generated/vendor paths, conditional variants retained). Qualifier never means QA success. For each row record eventual implementation commit, evidence and OS result independently. Some settings are *categories*, not individual toggles; inventory their child controls in the relevant implementation slice. Backend request labels and callbacks are **not** the Dart API; see [contract](BRIDGE_CONTRACT.md).

### Page: 13 variants

| Legacy symbol | Stable declaration | Transfer decision | Android 1.1.0 | iOS 1.1.0 |
|---|---|---|---|---|
| `Page::Home` | `src/ui/mod.rs:118` | Port behavior, add focused test | Not ported | Not ported |
| `Page::ListenAgain` | `src/ui/mod.rs:120` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Explore` | `src/ui/mod.rs:121` | Port behavior, add focused test | Not ported | Not ported |
| `Page::NewReleases` | `src/ui/mod.rs:123` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Mood` | `src/ui/mod.rs:125` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Library` | `src/ui/mod.rs:126` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Search` | `src/ui/mod.rs:127` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Album` | `src/ui/mod.rs:128` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Playlist` | `src/ui/mod.rs:129` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Artist` | `src/ui/mod.rs:130` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Settings` | `src/ui/mod.rs:131` | Port behavior, add focused test | Not ported | Not ported |
| `Page::Transfer` | `src/ui/mod.rs:133` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |
| `Page::Jam` | `src/ui/mod.rs:135` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |

### LibTab: 9 variants

| Legacy symbol | Stable declaration | Transfer decision | Android 1.1.0 | iOS 1.1.0 |
|---|---|---|---|---|
| `LibTab::Playlists` | `src/ui/mod.rs:140` | Port behavior, add focused test | Not ported | Not ported |
| `LibTab::Saved` | `src/ui/mod.rs:142` | Port behavior, add focused test | Not ported | Not ported |
| `LibTab::Songs` | `src/ui/mod.rs:144` | Port behavior, add focused test | Not ported | Not ported |
| `LibTab::Albums` | `src/ui/mod.rs:145` | Port behavior, add focused test | Not ported | Not ported |
| `LibTab::Artists` | `src/ui/mod.rs:147` | Port behavior, add focused test | Not ported | Not ported |
| `LibTab::Podcasts` | `src/ui/mod.rs:149` | Shared enum only; verify reference reachability, do not infer a public mobile tab | Not ported | Not ported |
| `LibTab::History` | `src/ui/mod.rs:150` | Port behavior, add focused test | Not ported | Not ported |
| `LibTab::Uploads` | `src/ui/mod.rs:151` | Port behavior, add focused test | Not ported | Not ported |
| `LibTab::Downloads` | `src/ui/mod.rs:153` | Port behavior, add focused test | Not ported | Not ported |

### NpTab: 5 variants

| Legacy symbol | Stable declaration | Transfer decision | Android 1.1.0 | iOS 1.1.0 |
|---|---|---|---|---|
| `NpTab::Lyrics` | `src/ui/mod.rs:186` | Port behavior, add focused test | Not ported | Not ported |
| `NpTab::UpNext` | `src/ui/mod.rs:187` | Port behavior, add focused test | Not ported | Not ported |
| `NpTab::Related` | `src/ui/mod.rs:188` | Port behavior, add focused test | Not ported | Not ported |
| `NpTab::Comments` | `src/ui/mod.rs:189` | Port behavior, add focused test | Not ported | Not ported |
| `NpTab::Art` | `src/ui/mod.rs:191` | Port behavior, add focused test | Not ported | Not ported |

### Dialog: 12 variants

| Legacy symbol | Stable declaration | Transfer decision | Android 1.1.0 | iOS 1.1.0 |
|---|---|---|---|---|
| `Dialog::PickPlaylist` | `src/ui/mod.rs:476` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::NewPlaylist` | `src/ui/mod.rs:481` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::EditPlaylist` | `src/ui/mod.rs:486` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::ConfirmDelete` | `src/ui/mod.rs:494` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::ConfirmDeleteUpload` | `src/ui/mod.rs:499` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::ConfirmClearCache` | `src/ui/mod.rs:504` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::ConfirmAddDuplicates` | `src/ui/mod.rs:507` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::Collaborate` | `src/ui/mod.rs:515` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |
| `Dialog::SongInfo` | `src/ui/mod.rs:522` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::Description` | `src/ui/mod.rs:529` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::ManualLyrics` | `src/ui/mod.rs:534` | Port behavior, add focused test | Not ported | Not ported |
| `Dialog::AlbumCover` | `src/ui/mod.rs:535` | Port behavior, add focused test | Not ported | Not ported |

### DeviceAction: 5 variants

| Legacy symbol | Stable declaration | Transfer decision | Android 1.1.0 | iOS 1.1.0 |
|---|---|---|---|---|
| `DeviceAction::Like` | `src/ui/actions.rs:23` | Explicit device namespace; no implicit cloud update | Not ported | Not ported |
| `DeviceAction::LikeHeard` | `src/ui/actions.rs:24` | Explicit device namespace; no implicit cloud update | Not ported | Not ported |
| `DeviceAction::Save` | `src/ui/actions.rs:25` | Explicit device namespace; no implicit cloud update | Not ported | Not ported |
| `DeviceAction::Add` | `src/ui/actions.rs:26` | Explicit device namespace; no implicit cloud update | Not ported | Not ported |
| `DeviceAction::New` | `src/ui/actions.rs:27` | Explicit device namespace; no implicit cloud update | Not ported | Not ported |

### SettingsTab: 19 variants

| Legacy symbol | Stable declaration | Transfer decision | Android 1.1.0 | iOS 1.1.0 |
|---|---|---|---|---|
| `SettingsTab::Playback` | `src/ui/pages.rs:4254` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Sound` | `src/ui/pages.rs:4255` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Equalizer` | `src/ui/pages.rs:4256` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Lyrics` | `src/ui/pages.rs:4257` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Videos` | `src/ui/pages.rs:4258` | Hidden on stable mobile; adapt user-facing video separately | Not ported | Not ported |
| `SettingsTab::Content` | `src/ui/pages.rs:4259` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Themes` | `src/ui/pages.rs:4260` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Appearance` | `src/ui/pages.rs:4261` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Mini` | `src/ui/pages.rs:4262` | No literal desktop window/IPC page on mobile | N/A literal desktop page | N/A literal desktop page |
| `SettingsTab::AppIcon` | `src/ui/pages.rs:4263` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Account` | `src/ui/pages.rs:4265` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |
| `SettingsTab::Connections` | `src/ui/pages.rs:4266` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |
| `SettingsTab::Discord` | `src/ui/pages.rs:4267` | No literal desktop window/IPC page on mobile | N/A literal desktop page | N/A literal desktop page |
| `SettingsTab::General` | `src/ui/pages.rs:4268` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Downloads` | `src/ui/pages.rs:4269` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Shortcuts` | `src/ui/pages.rs:4270` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Advanced` | `src/ui/pages.rs:4271` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::Updates` | `src/ui/pages.rs:4272` | Port behavior, add focused test | Not ported | Not ported |
| `SettingsTab::About` | `src/ui/pages.rs:4273` | Port behavior, add focused test | Not ported | Not ported |

### Action: 71 variants

| Legacy symbol | Stable declaration | Transfer decision | Android 1.1.0 | iOS 1.1.0 |
|---|---|---|---|---|
| `Action::Play` | `src/ui/mod.rs:291` | Port behavior, add focused test | Not ported | Not ported |
| `Action::PlayFound` | `src/ui/mod.rs:294` | Port behavior, add focused test | Not ported | Not ported |
| `Action::PlayOffline` | `src/ui/mod.rs:295` | Port behavior, add focused test | Not ported | Not ported |
| `Action::PlayAll` | `src/ui/mod.rs:297` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Shuffle` | `src/ui/mod.rs:299` | Port behavior, add focused test | Not ported | Not ported |
| `Action::PlayCollection` | `src/ui/mod.rs:300` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueCollection` | `src/ui/mod.rs:302` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Open` | `src/ui/mod.rs:304` | Port behavior, add focused test | Not ported | Not ported |
| `Action::OpenLink` | `src/ui/mod.rs:306` | Port behavior, add focused test | Not ported | Not ported |
| `Action::PlayNext` | `src/ui/mod.rs:307` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Enqueue` | `src/ui/mod.rs:308` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Radio` | `src/ui/mod.rs:309` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Mix` | `src/ui/mod.rs:311` | Port behavior, add focused test | Not ported | Not ported |
| `Action::SongInfo` | `src/ui/mod.rs:313` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Description` | `src/ui/mod.rs:315` | Port behavior, add focused test | Not ported | Not ported |
| `Action::PreviewAlbumCover` | `src/ui/mod.rs:316` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Go` | `src/ui/mod.rs:317` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueJump` | `src/ui/mod.rs:318` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueRemove` | `src/ui/mod.rs:319` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueRemoveMany` | `src/ui/mod.rs:321` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueNext` | `src/ui/mod.rs:323` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueClear` | `src/ui/mod.rs:325` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Undo` | `src/ui/mod.rs:327` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueMove` | `src/ui/mod.rs:330` | Port behavior, add focused test | Not ported | Not ported |
| `Action::QueueInsert` | `src/ui/mod.rs:338` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Seek` | `src/ui/mod.rs:342` | Port behavior, add focused test | Not ported | Not ported |
| `Action::LoopStart` | `src/ui/mod.rs:344` | Port behavior, add focused test | Not ported | Not ported |
| `Action::LoopEnd` | `src/ui/mod.rs:345` | Port behavior, add focused test | Not ported | Not ported |
| `Action::LoopClear` | `src/ui/mod.rs:346` | Port behavior, add focused test | Not ported | Not ported |
| `Action::ToggleVideo` | `src/ui/mod.rs:348` | Adapt to permitted inline/fullscreen/native PiP; desktop mini-window N/A | Not ported | Not ported |
| `Action::SongVideo` | `src/ui/mod.rs:351` | Adapt to permitted inline/fullscreen/native PiP; desktop mini-window N/A | Not ported | Not ported |
| `Action::Like` | `src/ui/mod.rs:352` | Port behavior, add focused test | Not ported | Not ported |
| `Action::MobileLikeNotice` | `src/ui/mod.rs:354` | Port behavior, add focused test | Not ported | Not ported |
| `Action::LikeHeard` | `src/ui/mod.rs:356` | Port behavior, add focused test | Not ported | Not ported |
| `Action::LikeMany` | `src/ui/mod.rs:362` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Dislike` | `src/ui/mod.rs:363` | Port behavior, add focused test | Not ported | Not ported |
| `Action::RemoveLike` | `src/ui/mod.rs:364` | Port behavior, add focused test | Not ported | Not ported |
| `Action::RemoveDislike` | `src/ui/mod.rs:365` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Hide` | `src/ui/mod.rs:367` | Port behavior, add focused test | Not ported | Not ported |
| `Action::UnhideSong` | `src/ui/mod.rs:368` | Port behavior, add focused test | Not ported | Not ported |
| `Action::HideArtist` | `src/ui/mod.rs:369` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Share` | `src/ui/mod.rs:370` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Pin` | `src/ui/mod.rs:372` | Port behavior, add focused test | Not ported | Not ported |
| `Action::HideInSidebar` | `src/ui/mod.rs:375` | Port behavior, add focused test | Not ported | Not ported |
| `Action::SpeedDial` | `src/ui/mod.rs:377` | Port behavior, add focused test | Not ported | Not ported |
| `Action::AddToPlaylist` | `src/ui/mod.rs:378` | Port behavior, add focused test | Not ported | Not ported |
| `Action::RemoveFromPlaylist` | `src/ui/mod.rs:380` | Port behavior, add focused test | Not ported | Not ported |
| `Action::RemoveQueuedFromPlaylist` | `src/ui/mod.rs:382` | Port behavior, add focused test | Not ported | Not ported |
| `Action::PlaylistMove` | `src/ui/mod.rs:384` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Download` | `src/ui/mod.rs:389` | Authorized local/provider material only; success/duplicate/failure | Not ported | Not ported |
| `Action::DownloadMany` | `src/ui/mod.rs:392` | Authorized local/provider material only; success/duplicate/failure | Not ported | Not ported |
| `Action::ExportPlaylist` | `src/ui/mod.rs:394` | Authorized local/provider material only; success/duplicate/failure | Not ported | Not ported |
| `Action::SaveDownload` | `src/ui/mod.rs:400` | Authorized local/provider material only; success/duplicate/failure | Not ported | Not ported |
| `Action::DeleteDownload` | `src/ui/mod.rs:402` | Port behavior, add focused test | Not ported | Not ported |
| `Action::CancelDownload` | `src/ui/mod.rs:404` | Port behavior, add focused test | Not ported | Not ported |
| `Action::KeepDownloaded` | `src/ui/mod.rs:406` | Authorized local/provider material only; success/duplicate/failure | Not ported | Not ported |
| `Action::NewPlaylist` | `src/ui/mod.rs:407` | Port behavior, add focused test | Not ported | Not ported |
| `Action::EditPlaylist` | `src/ui/mod.rs:408` | Port behavior, add focused test | Not ported | Not ported |
| `Action::SortPlaylist` | `src/ui/mod.rs:410` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Collaborate` | `src/ui/mod.rs:412` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |
| `Action::DeletePlaylist` | `src/ui/mod.rs:413` | Port behavior, add focused test | Not ported | Not ported |
| `Action::DeleteUpload` | `src/ui/mod.rs:415` | Port behavior, add focused test | Not ported | Not ported |
| `Action::SaveToLibrary` | `src/ui/mod.rs:417` | Port behavior, add focused test | Not ported | Not ported |
| `Action::DeviceLibrary` | `src/ui/mod.rs:419` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Subscribe` | `src/ui/mod.rs:421` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |
| `Action::HomeChip` | `src/ui/mod.rs:422` | Port behavior, add focused test | Not ported | Not ported |
| `Action::OpenNowPlaying` | `src/ui/mod.rs:423` | Port behavior, add focused test | Not ported | Not ported |
| `Action::Mini` | `src/ui/mod.rs:425` | Adapt to permitted inline/fullscreen/native PiP; desktop mini-window N/A | Not ported | Not ported |
| `Action::TogglePlay` | `src/ui/mod.rs:427` | Port behavior, add focused test | Not ported | Not ported |
| `Action::CloseMobilePlayback` | `src/ui/mod.rs:429` | Port behavior, add focused test | Not ported | Not ported |
| `Action::TransferPick` | `src/ui/mod.rs:431` | Gate by entitlement/service; test denied and unavailable cases | Not ported | Not ported |
