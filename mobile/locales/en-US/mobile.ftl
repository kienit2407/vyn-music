mobile-library = Your music
mobile-on-device = On this device
mobile-library-note = Music from your library, ready to play.
mobile-sources = Your library and streams
mobile-stream-source = Stream
mobile-library-title = Library
mobile-home-greeting = Good evening
mobile-home-subtitle = Your music, ready when you are.
mobile-listening-title = Pick up the rhythm.
mobile-listening-empty = Ready when you are.
mobile-listening-empty-note = Explore your music or pick something saved on this device.
mobile-open-collection = Open collection
mobile-listen-now = Listen now
mobile-featured = Featured
mobile-recent = Recently played
mobile-your-albums = Albums
mobile-your-artists = Artists
mobile-all-songs = All songs
mobile-pick-up = Pick up where you left off
mobile-no-recent = Nothing played yet

mobile-explore-subtitle = Browse your library by album, artist and source.
mobile-explore-albums = Albums
mobile-explore-artists = Artists
mobile-explore-streams = Streams
mobile-explore-empty = Nothing to explore yet
mobile-explore-empty-note = Add music to your library and it will show up here by album, artist and source.

mobile-search-hint = Search your library by title, artist or album.
mobile-search-empty = No matches
mobile-search-empty-note = Try a different title, artist or album.
mobile-search-tracks = Songs
mobile-search-albums = Albums
mobile-search-artists = Artists
mobile-quick-finds = Quick finds

mobile-play = Play
mobile-pause = Pause
mobile-back-to = Back
mobile-settings-open = Open settings
mobile-volume = Volume
mobile-empty = Your library is empty
mobile-empty-note = Import an audio file or an authorized stream to start listening.
mobile-error = This track could not be played.
mobile-paused = Paused
mobile-playing = Playing
mobile-ready = Ready to play

mobile-queue = Up next
mobile-queue-now = Now playing
mobile-queue-next = Next
mobile-queue-empty = The queue is empty
mobile-open-queue = Open queue
mobile-swipe-down = Swipe down to close
mobile-play-all = Play all
mobile-shuffle-play = Shuffle play
mobile-repeat-one = Repeat one
mobile-repeat-all = Repeat all
mobile-repeat-off = Repeat off
mobile-add-favorite = Add to favorites
mobile-remove-favorite = Remove from favorites
mobile-favorite = Favorite
mobile-play-track = Play track

mobile-songs = Songs
mobile-albums = Albums
mobile-artists = Artists
mobile-favorites = Favorites
mobile-streams = Streams
mobile-favorites-empty = No favorites yet
mobile-favorites-empty-note = Tap the heart on a song to keep it here.
mobile-streams-empty = No streams yet
mobile-streams-empty-note = Authorized stream URLs from your library appear here.
mobile-collection-empty = Nothing here yet
mobile-unknown-artist = Unknown artist
mobile-unknown-album = Unknown album
mobile-unknown-title = Untitled
mobile-source-local = On this device
mobile-source-stream = Stream

mobile-track-count = { $count ->
    [one] { $count } track
   *[other] { $count } tracks
}
mobile-album-count = { $count ->
    [one] { $count } album
   *[other] { $count } albums
}
mobile-artist-count = { $count ->
    [one] { $count } artist
   *[other] { $count } artists
}
mobile-song-count = { $count ->
    [one] { $count } song
   *[other] { $count } songs
}

mobile-settings-appearance = Appearance
mobile-settings-theme = Theme
mobile-settings-theme-system = System
mobile-settings-theme-dark = Dark
mobile-settings-theme-light = Light
mobile-settings-cover-colors = Cover colors
mobile-settings-cover-colors-desc = Let the current artwork tint the interface.
mobile-settings-language = Language
mobile-settings-language-desc = The app's own words, changed right away.
mobile-settings-language-system = System ({ $language })
mobile-settings-playback = Playback
mobile-settings-playback-desc = Shuffle, repeat, seek and volume live on the Now playing screen.
mobile-settings-about = About
mobile-settings-about-desc = Vyn for mobile, built from the ytm-rs library.
mobile-settings-version = Version { $version }
mobile-settings-local-note = Plays local audio and authorized stream URLs.

mobile-icon-note = Change the app icon on your Home Screen.
mobile-icon-change-failed = Could not change the app icon. Try again.

mobile-playlist-privacy-private-help = Only you can view this playlist.
mobile-playlist-privacy-link-help = Anyone with the link can view it.
mobile-playlist-privacy-public-help = Anyone can find and view it.
mobile-playlist-write-consent = Google may ask for broader YouTube management permission. Vyn uses it only for playlist changes you confirm.
mobile-playlist-write-unavailable = Wait for the current operation or choose up to 50 valid YouTube songs. Local files cannot be synced to YouTube.
mobile-playlist-write-denied = Playlist edit permission was not granted. You can still read your playlists.
mobile-playlist-write-partial = { $done } of { $total } changes completed. Refresh before trying again.
mobile-playlist-write-skipped = Updated { $done } items; skipped { $skipped } already in the playlist.
mobile-playlist-edited = Updated “{ $playlist }”.
mobile-playlist-deleted = Deleted “{ $playlist }”.
mobile-playlist-removed = Removed from “{ $playlist }”.
mobile-playlist-write-ok = Playlist updated.
mobile-playlist-write-failed = No changes were confirmed. Refresh before trying again.
mobile-playlist-write-already = Already in playlist.
mobile-playlist-remove-confirm = Remove “{ $title }” from “{ $playlist }”? This only removes the playlist item.
mobile-playlist-add-confirm = Add { $count } songs to “{ $playlist }”? Songs already there will be skipped.
mobile-radio-unavailable = Similar songs are unavailable for local audio without a catalog ID. Your queue is unchanged.
mobile-radio-loading = Finding similar songs…
mobile-radio-added = { $count } similar songs added to Up next.
mobile-radio-empty = No eligible similar songs were found.
mobile-radio-failed = Couldn't load similar songs. Please try again.
mobile-radio-queue-changed = Your queue changed while finding similar songs. It was left unchanged.
mobile-device-source = Device
mobile-youtube-source = YouTube
mobile-device-imports = Imports
mobile-device-like-song = Like on this device
mobile-device-unlike-song = Remove local like
mobile-device-save-song = Save to library
mobile-device-unsave-song = Remove from library
mobile-device-add-playlist = Add to device playlist
mobile-device-playlist-added =
    { $count ->
        [one] Added 1 song to “{ $playlist }”.
       *[other] Added { $count } songs to “{ $playlist }”.
    }
mobile-device-playlist-already = Already in “{ $playlist }”.
mobile-device-playlist-added-skipped = Added { $count } to “{ $playlist }”; { $skipped } already there.
mobile-device-playlist-created = Created “{ $playlist }”.
mobile-device-playlist-created-with-songs =
    { $count ->
        [one] Created “{ $playlist }” and added 1 song.
       *[other] Created “{ $playlist }” and added { $count } songs.
    }
mobile-device-new-playlist = New device playlist
mobile-device-playlists-empty = Create a playlist of online song references, saved on this device.
mobile-device-library-write-failed = Could not save the device library. Your existing library was kept.
mobile-device-library-unavailable = Device library is unavailable. Existing data has been kept.
mobile-youtube-library-write-unsupported = This YouTube library action is not supported. Your device library is separate.
mobile-device-file-unavailable = Local audio unavailable
mobile-device-only-note = Only online song references are saved here. Files stay in Imports or Downloads.
mobile-device-track-actions = Song actions
mobile-device-move-up = Move up
mobile-device-move-down = Move down
mobile-device-copy-choice = Your device library stays separate. Open one device playlist if you want to preview copying its supported music references to YouTube.
mobile-device-keep-separate = Keep libraries separate
mobile-device-copy-privacy = Create a private copy on YouTube with only the playlist title and supported song IDs. No audio, file paths, history, or device data is uploaded.
mobile-device-copy-limit = Select a playlist with 1–50 supported YouTube music references to preview. Imported audio stays on your device.
mobile-device-copy-preview = Preview private copy
mobile-device-copy-preview-count = Eligible: { $eligible } · Skipped: { $skipped } · Duplicates: { $duplicates }
mobile-device-copy-confirm = Create private copy
mobile-device-copy-complete = This playlist copy is already complete.
mobile-device-copy-review = A previous copy needs review. Nothing will be overwritten.
mobile-device-copy-unavailable = Playlist copy is unavailable. Your local playlist is unchanged.
mobile-device-copy-report = Copied { $done } of { $total } references. Skipped { $skipped }.
mobile-device-copy-partial = Copied { $done } of { $total } so far. Review before continuing.
mobile-vibe-normal = Normal
mobile-vibe-slowed = Slowed
mobile-vibe-daycore = Daycore
mobile-vibe-nightcore = Nightcore
mobile-vibe-sped-up = Sped up
mobile-sound-remembered = Sound settings saved for this song.
mobile-sound-forgotten = Restored your usual sound settings.
mobile-sound-save-failed = Couldn't save the sound settings for this song. Please try again.

# Private device recap: measured playback of imported audio only.
mobile-recap-title = Recap
mobile-recap-week = 7 days
mobile-recap-month = 30 days
mobile-recap-year = 365 days
mobile-recap-heard = Measured listening time
mobile-recap-less-second = Less than 1 sec
mobile-recap-seconds = { $n } sec
mobile-recap-minutes = { $n } min
mobile-recap-hours = { $h }h { $m }m
mobile-recap-top-tracks = Top tracks
mobile-recap-top-artists = Top artists
mobile-recap-empty = Play an imported audio file to start your Recap.
mobile-recap-insufficient = Rankings appear after 10 seconds of measured listening.
mobile-recap-explanation = Imported audio only, measured since this feature was enabled. Time while the app is suspended may be missing. UTC days; stored only on this device for up to 365 days.
mobile-recap-shared-credit = Listening time is shared between credited artists.
mobile-recap-limited = The total includes all measured time. Rankings omit some songs because the local detail limit was reached.
mobile-recap-read-error = Could not read Recap. Existing data has been kept.
mobile-recap-save-error = Recent stats could not be saved yet.
mobile-recap-no-names = No credited names for this period.
mobile-recap-unknown = Unknown track
mobile-playlist-reversed = Reverse order (view)
mobile-playlist-manual-order-only = Move songs in Custom order with Find cleared and all songs shown.

mobile-shuffle-mode-title = Shuffle mode
mobile-shuffle-mode-off = Shuffle off
mobile-shuffle-mode-random = Random shuffle
mobile-shuffle-mode-balanced = Balanced shuffle
mobile-shuffle-mode-desc = Off, Random or Balanced. Balanced separates artists and albums; no suggested songs.
mobile-shuffle-reshuffle = Reshuffle
mobile-shuffle-enable-first = Turn on shuffle first.
mobile-shuffle-needs-movable = At least two movable upcoming songs are needed.
mobile-shuffle-reordered = Queue reshuffled.
mobile-shuffle-unchanged = The order stayed the same.
mobile-shuffle-jam-note = Shuffle modes are unavailable in a Jam.

mobile-vibe-title = Speed & reverb presets
mobile-vibe-desc = Apply a quick speed and reverb setting. These are ordinary playback settings, separate from a song's remembered EQ.
mobile-sound-jam-disabled = Unavailable in Jam
mobile-eq-memory-title = Sound for this song
mobile-eq-memory-desc = Remember this song’s equalizer, speed, pitch and reverb. Other songs use your usual settings.
mobile-eq-memory-song = Current song: { $title }
mobile-eq-no-song = Select a song to remember its sound settings.
mobile-eq-buffering = Wait until the song finishes preparing.
mobile-eq-remember = Remember for this song
mobile-eq-update = Update saved sound
mobile-eq-forget = Forget saved sound
mobile-eq-memory-saved = Sound saved
mobile-nowplaying-sound-menu = Sound effects
mobile-device-online-no-copy = Online · no offline copy
mobile-device-open-online = Open in YouTube Music
mobile-device-now-playing = Now playing
mobile-device-link-unavailable = Song link unavailable
mobile-device-open-online-failed = Could not open YouTube Music.
mobile-device-play-local = Play local
mobile-device-shuffle-local = Shuffle local
mobile-device-online-play-help = These are saved song references, not downloaded audio. Tap Open online to listen on YouTube Music.
mobile-device-mixed-play-help = Play local and Shuffle local use imported files only. Online songs open on YouTube Music.
mobile-device-playlist-imports-separate = Local audio stays in Imports or Downloads. Playlists contain only saved catalog references; this selection was not added.
mobile-device-legacy-import-collections = Previously saved local collections
mobile-device-legacy-import-note = Imported files from older playlists are kept here, separately from online playlists.
mobile-device-delete-catalog-keeps-imports = Only the online playlist references will be removed. Its previous imported files and collection remain in Imports.
mobile-downloads-empty = No downloads yet.

# Mobile QA: instructions reflect touch use and the actual restart-only locale.
mobile-ratings-list-icons-desc = Show ratings beside song durations.
mobile-volume-step-desc = How much Vyn's Volume up or down command adjusts its own volume.
mobile-zoom-desc = Make Vyn's interface larger or smaller. This changes the app's own display size.
mobile-zoom-effective = Actual size: { $size }. Your chosen size stays saved.
mobile-language-restart = Close and reopen Vyn to use { $language }.
mobile-language-font-warning = Some characters in this language may not display on this device yet.
mobile-about-tagline = A native music player for your phone and tablet.
mobile-about-upstream = Upstream and license
mobile-about-license = Based on Aeri / ytm-rs, licensed under GNU GPL-3.0-only.
mobile-about-license-short = Aeri / ytm-rs · GPL-3.0-only

# Community themes
mobile-themes-community = Community themes
mobile-themes-browse = Browse community themes
mobile-themes-popular = Popular
mobile-themes-new = New
mobile-themes-new-count = New ({ $count })
mobile-themes-check-updates = Check for theme updates
mobile-themes-search = Find community themes
mobile-themes-no-results = No themes match this search.
mobile-themes-loading = Loading themes…
mobile-themes-load-failed = Couldn't load community themes.
mobile-themes-more = Show more
mobile-themes-retry = Retry
mobile-themes-age =
    { $days ->
        [0] Added today
        [one] Added yesterday
       *[other] Added { $days } days ago
    }
mobile-themes-download-count =
    { $count ->
        [one] { $count } download
       *[other] { $count } downloads
    }
mobile-themes-install = Install
mobile-themes-import = Import theme file
mobile-themes-installing = Installing…
mobile-themes-apply = Apply
mobile-themes-selected = In use
mobile-themes-update = Update to v{ $version }
mobile-themes-installed = “{ $name }” is ready to use.
mobile-themes-invalid = The downloaded theme is invalid.
mobile-themes-unsupported = This theme uses a format this version of Vyn doesn't support yet.
mobile-themes-limit = Vyn has reached its limit for installed themes.
mobile-themes-write-error = Vyn couldn't save this theme.
mobile-themes-download-failed = The theme couldn't be downloaded.
mobile-themes-versions-failed = Couldn't check for theme updates.
mobile-themes-already-installed = A theme with that name is already installed.
mobile-themes-installed-heading = Installed themes
mobile-themes-remove = Remove theme
mobile-themes-remove-question = Remove “{ $name }” from Vyn?
mobile-themes-remove-error = Vyn couldn't remove this theme.
mobile-themes-cancel = Cancel

mobile-cached-library = Cached library
mobile-cached-note = Temporary copies of files you choose. Original files, Imports and Downloads are kept separately. Clear cache in Storage to remove these copies.
mobile-cached-pick = Play and cache a file
mobile-cached-empty = No cached files yet.
mobile-cached-not-retained = This file can play now but could not be retained in cache.
mobile-file-cached = File cached.
mobile-no-file-cached = No file was cached.
mobile-no-files-imported = No files were imported.
mobile-no-file-exported = No file was exported.
mobile-cached-file-unavailable = Cached file unavailable

mobile-link-explanation = On Aeri desktop, open Link and show the pairing code. Enter the Mac's local IP and code here. This session can show playback status, adjust volume and pause; it does not sync playlists or play remote music.
mobile-link-address = Desktop LAN address
mobile-link-code = Six-digit pairing code
mobile-link-connect = Pair for this session
mobile-link-pairing = Checking pairing code…
mobile-link-cancel = Cancel
mobile-link-disconnect = Disconnect
mobile-link-playing = Desktop is playing
mobile-link-paused = Desktop is paused
mobile-link-loading = Desktop is loading
mobile-link-pause = Pause desktop
mobile-link-invalid-address = Enter a private local network IP address.
mobile-link-failed-code = Pairing refused. Check the code and try again.
mobile-link-failed = Could not connect to Aeri desktop.
mobile-link-disconnected = Disconnected.
mobile-link-revoke-note = The session ends when you leave this page. Reconnect manually if you remembered the computer, or pair again. To remove Vyn from the desktop's paired devices, use Forget on Aeri desktop.
mobile-link-waiting-status = Connected. Waiting for desktop status…

mobile-recap-story = Recap story
mobile-recap-story-local = Measured on this device · imported audio
mobile-recap-save-svg = Save card (SVG)
mobile-recap-export-error = Could not create recap card.
mobile-recap-exported = Recap card saved.

mobile-cached-limit-confirm = Lower to { $limit } MB? Older inactive cache copies will be removed. Originals, Imports, Downloads and the current file are kept.
mobile-cached-limit-apply = Lower limit
mobile-cached-limit-saved = Cache limit saved
mobile-cached-limit-failed = Cache limit unchanged. Stop playing cached files or free space and try again.

mobile-link-reconnect = Reconnect remembered desktop
mobile-link-forget = Forget on Vyn
mobile-link-remember = Remember this computer securely
mobile-link-existing = To remember another desktop, forget the existing one first.
mobile-link-vault-failed = Secure storage is unavailable. Use a new pairing code; Vyn never saves a plaintext key.

mobile-rating-write-failed = Could not confirm your YouTube rating.
mobile-liked-official = Liked music-category videos on YouTube (not every YouTube Music library item).
mobile-liked-partial = Showing a limited portion of your liked videos.
mobile-liked-read-failed = Could not read liked videos. Try again.

mobile-link-volume = Volume

mobile-recap-save-png = Save PNG

mobile-speed-effects-desc = Adjust speed, pitch and reverb. Lyrics stay in sync.

mobile-settings-keep-screen-on-desc = Keep this app’s screen on while music is playing in the foreground. Pausing or leaving the app lets the system turn the display off normally.

mobile-settings-output-device-desc = Choose this device’s speakers, headphones or a network speaker. If unavailable, use the system default.
mobile-settings-this-device = This device
mobile-settings-local-network-desc = Find AirPlay and Chromecast speakers on your network. Allow local network access if prompted.
mobile-settings-local-network-hint = Allow local network access if prompted.
mobile-settings-font-desc = Choose an available font for the app and lyrics.
mobile-settings-local-playback-control = Local playback control
mobile-settings-local-playback-control-desc = Allow compatible apps on this device to control playback over a local connection.
mobile-settings-lastfm-unavailable = Last.fm isn't available in this build of Vyn.
mobile-settings-app-title = App
mobile-settings-media-controls-desc = Show playback controls on the Lock Screen and in system media controls. Off disconnects system playback controls.
mobile-settings-file-desc = Save or import preferences from another device. Sign-in, accounts, device-specific settings and download folder are excluded. Reopen Vyn after importing.
mobile-settings-proxy-desc = Send Vyn’s network requests through a proxy.
mobile-settings-proxy-environment-none = No HTTPS_PROXY or ALL_PROXY is set. Vyn connects directly.
mobile-transfer-spotify-unavailable = Spotify sign-in is unavailable on mobile. Public playlists can still be transferred.

mobile-drag-reorder = Drag to reorder

mobile-rating-updating = Updating like…

mobile-settings-hidden-home-none = No sections hidden. Open the menu next to a Home section title to hide it.

mobile-artist-singles-eps = Singles & EPs

mobile-microphone-no-input = No microphone input is available. Check your audio device.

mobile-lyrics-timing = Sync lyrics

mobile-rating-unknown = Could not determine like status. Try again later.
mobile-rating-wait = Loading like status. Try again shortly.

mobile-microphone-permission-title = Microphone access
mobile-microphone-route-changed = The microphone’s audio connection was interrupted. Try recognizing the song again.
mobile-microphone-later = Not now
