//! The mobile shell: the desktop's whole app, included module for module from
//! `src/`, run in a phone-sized viewport. Everything below the shell is the
//! desktop's own code — the same `ui::App`, the same `backend`, the same rodio
//! `audio` — so the UI and the playback are the desktop's, not a copy.
//!
//! What the desktop's `main.rs` does around the app and this doesn't: the tray
//! (a stub that always says unsupported, so the setting turns itself off with a
//! reason), the window decorations and title bar work, the updater's relaunches,
//! the deep links and the protocol registration. The safe area comes from
//! egui-winit on iOS and from `android_insets` on Android.

// The included desktop modules keep their desktop entry points (title bar setup,
// the updater's relaunch helpers, the webview child modes), which a phone never
// calls: they are dead here, not gone.
#![allow(dead_code)]

// First: its tr! is used everywhere after.
#[macro_use]
#[path = "../../src/i18n.rs"]
mod i18n;

#[path = "../../src/appicon.rs"]
mod appicon;
#[path = "../../src/autostart.rs"]
mod autostart;
#[path = "../../src/fullscreen.rs"]
mod fullscreen;
mod hls;
#[path = "../../src/proxy.rs"]
mod proxy;
#[path = "../../src/renderer.rs"]
mod renderer;
#[path = "../../src/rtss.rs"]
mod rtss;
mod airplay;
#[path = "../../src/chromecast.rs"]
mod chromecast;
#[path = "../../src/art.rs"]
mod art;
mod audio;
#[path = "../../src/awake.rs"]
mod awake;
#[path = "../../src/backdrop.rs"]
mod backdrop;
#[path = "../../src/backend.rs"]
mod backend;
#[path = "../../src/bidi.rs"]
mod bidi;
#[path = "../../src/cache.rs"]
mod cache;
#[path = "../../src/canvas.rs"]
mod canvas;
#[path = "../../src/deeplink.rs"]
mod deeplink;
#[path = "../../src/destination.rs"]
mod destination;
#[path = "../../src/discord.rs"]
mod discord;
#[path = "../../src/downloads.rs"]
mod downloads;
#[path = "../../src/hotkeys.rs"]
mod hotkeys;
#[path = "../../src/images.rs"]
mod images;
#[path = "../../src/jam.rs"]
mod jam;
#[path = "../../src/innertube.rs"]
mod innertube;
#[path = "../../src/jsc.rs"]
mod jsc;
#[path = "../../src/lastfm.rs"]
mod lastfm;
#[path = "../../src/scrobble_store.rs"]
mod scrobble_store;
#[cfg(test)]
#[path = "../../src/scrobble_tests.rs"]
mod scrobble_tests;
#[path = "../../src/login.rs"]
mod login;
#[path = "../../src/link.rs"]
mod link;
#[path = "../../src/listenbrainz.rs"]
mod listenbrainz;
#[path = "../../src/locale.rs"]
mod locale;
#[path = "../../src/lyrics.rs"]
mod lyrics;
#[path = "../../src/lyrics_cache.rs"]
mod lyrics_cache;
#[path = "../../src/m4a.rs"]
mod m4a;
mod media;
#[path = "../../src/model.rs"]
mod model;
#[path = "../../src/node.rs"]
mod node;
#[path = "../../src/notify.rs"]
mod notify;
#[path = "../../src/open.rs"]
mod open;
#[path = "../../src/opus.rs"]
mod opus;
#[path = "../../src/playlist_export.rs"]
mod playlist_export;
#[path = "../../src/preset.rs"]
mod preset;
#[path = "../../src/recognize/mod.rs"]
mod recognize;
#[path = "../../src/remote.rs"]
mod remote;
#[path = "../../src/shader.rs"]
mod shader;
#[path = "../../src/sponsorblock.rs"]
mod sponsorblock;
#[path = "../../src/stream.rs"]
mod stream;
#[cfg(any(test, target_os = "ios", target_os = "android"))]
#[path = "../../src/mobile_audio_details.rs"]
mod mobile_audio_details;
#[cfg(any(target_os = "ios", target_os = "android"))]
#[path = "../../src/mobile_audio_cache.rs"]
mod mobile_audio_cache;
#[path = "../../src/theme.rs"]
mod theme;
#[path = "../../src/transfer/mod.rs"]
mod transfer;
#[path = "../../src/translate.rs"]
mod translate;
#[path = "../../src/trim.rs"]
mod trim;
#[path = "../../src/turnstile.rs"]
mod turnstile;
#[path = "../../src/ui/mod.rs"]
mod ui;
#[path = "../../src/update.rs"]
mod update;
#[cfg(any(target_os="ios",target_os="android"))]
mod mobile_update;
#[path = "../../src/video.rs"]
mod video;
#[path = "../../src/webmusic.rs"]
mod webmusic;
#[path = "../../src/ytdlp.rs"]
mod ytdlp;
#[path = "../../src/ytm.rs"]
mod ytm;
#[path = "../../src/vault.rs"]
mod vault;
#[path = "../../src/ytmapi.rs"]
mod ytmapi;

// No system tray on a phone: the same API, always saying unsupported, so the
// setting turns itself off with the reason under it as on a system without one.
#[path = "tray_stub.rs"]
mod tray;

#[cfg(target_os = "android")]
mod android_back;
#[cfg(target_os = "android")]
mod android_insets;
#[cfg(target_os = "android")]
mod android_update;
#[cfg(target_os = "android")]
mod android_media;
#[cfg(any(target_os = "android", target_os = "ios"))]
mod documents;
#[cfg(any(target_os = "android", target_os = "ios"))]
mod mobile_icon;
mod launch_splash;
#[cfg(any(test, target_os = "android", target_os = "ios"))]
mod system_text_scale;
#[cfg(any(test, target_os = "android", target_os = "ios"))]
mod link_vault;
mod private_log;
#[cfg(any(target_os = "android", target_os = "ios"))]
mod native_link_route;
#[cfg(any(target_os = "android", target_os = "ios"))]
mod native_links;
#[cfg(any(test, target_os = "android", target_os = "ios"))]
mod network_path;
#[cfg(any(target_os = "android", target_os = "ios"))]
mod native_google;
#[cfg(any(test, target_os = "ios", target_os = "android"))]
mod google_playlists;
#[cfg(any(test, target_os = "ios", target_os = "android"))]
mod library_sync;
#[cfg(any(target_os = "android", target_os = "ios"))]
mod microphone;
#[cfg(target_os = "ios")]
mod ios_insets;

use std::sync::{Arc, OnceLock};

use crossbeam_channel::unbounded;

/// Window size for a desktop preview. A phone's window size belongs to the OS;
/// the shared UI must not try to grow it to the desktop's minimum width.
pub const DEFAULT_SIZE: [f32; 2] = [1200.0, 780.0];
#[cfg(not(any(target_os = "android", target_os = "ios")))]
pub const MIN_SIZE: [f32; 2] = [760.0, 480.0];
#[cfg(any(target_os = "android", target_os = "ios"))]
pub const MIN_SIZE: [f32; 2] = [0.0, 0.0];

/// Where the app keeps its data: a `YTM_DATA_DIR` profile if set, else the system's
/// per-app data directory (the app's own files on both phones).
pub fn data_dir() -> std::path::PathBuf {
    if let Some(d) = std::env::var_os("YTM_DATA_DIR") {
        return d.into();
    }
    // Android has no home directory; the system hands the app its own data dir.
    #[cfg(target_os = "android")]
    {
        let dir = android_insets::data_dir();
        std::fs::create_dir_all(&dir).ok();
        dir
    }
    #[cfg(not(target_os = "android"))]
    directories::ProjectDirs::from("", "", "ytm-rs").expect("no home directory").data_dir().to_path_buf()
}

/// The desktop session is never Wayland on a phone.
pub fn wayland_session() -> bool {
    false
}

/// Milliseconds since 1970, by the system clock (0 should it be set before then).
pub fn unix_ms() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64)
}

/// Seconds since 1970, by the system clock.
pub fn unix_secs() -> u64 {
    unix_ms() / 1000
}

/// This run's window is never a Wayland one.
pub fn wayland_window() -> bool {
    false
}

/// Whether the switch `key` was last saved on: read from the settings file itself.
pub(crate) fn saved_on(app_ron: &str, key: &str) -> bool {
    app_ron.split_whitespace().collect::<String>().contains(&format!("\"{key}\":\"1\""))
}

/// Desktop and iOS entry point. Android enters through `android_main` below.
pub fn run() -> eframe::Result {
    init_logging();
    #[cfg(target_os = "ios")]
    unsafe {
        unsafe extern "C" { fn ytm_audio_session(); }
        ytm_audio_session();
    }
    eframe::run_native("Vyn", native_options(), Box::new(|cc| boxed(create_app(cc))))
}

/// Android entry point: the system loads the cdylib and calls this from the
/// activity's main thread.
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
#[allow(improper_ctypes_definitions)]
pub extern "system" fn android_main(app: winit::platform::android::activity::AndroidApp) {
    android_insets::set_app(app.clone());
    init_logging();
    let mut options = native_options();
    options.android_app = Some(app);
    options.wgpu_options.on_first_present = Some(|| {
        if let Err(error) = android_insets::with_activity(|env, activity| {
            env.call_method(activity, "firstFramePresented", "()V", &[])?;
            Ok(())
        }) {
            log::warn!("unable to finish Android launch surface: {error}");
        }
    });
    if let Err(error) = eframe::run_native("Vyn", options, Box::new(|cc| boxed(create_app(cc)))) {
        log::error!("mobile app failed: {error}");
    }
    android_media::finish_task_audio();
}

/// eframe wants the creation error boxed; the app's own errors are anyhow's.
fn boxed(result: anyhow::Result<Box<dyn eframe::App>>) -> Result<Box<dyn eframe::App>, Box<dyn std::error::Error + Send + Sync>> {
    result.map_err(Into::into)
}

/// The desktop's `main.rs` creation callback, minus the window work: no title bar
/// or tray setup, no deep-link pipe, no updater relaunch. The app itself is the
/// desktop's `ui::App`, wired the same way.
fn create_app(cc: &eframe::CreationContext<'_>) -> anyhow::Result<Box<dyn eframe::App>> {
    let language = cc.storage.and_then(|storage| storage.get_string("language")).filter(|l| !l.is_empty());
    // Set the locale before any background work can format its first message.
    i18n::init(language.as_deref());

    let ctx = cc.egui_ctx.clone();
    theme::install_style(&ctx);
    theme::install_fonts(&ctx, "inter", &[]);
    theme::warm_fonts(&ctx);

    // Background threads wake the UI through this; set once the context exists.
    static CTX: OnceLock<egui::Context> = OnceLock::new();
    let _ = CTX.set(ctx.clone());
    #[cfg(any(target_os = "android", target_os = "ios"))]
    native_links::listen(&ctx);
    #[cfg(any(target_os = "android", target_os = "ios"))]
    network_path::listen(&ctx);
    #[cfg(target_os = "android")]
    static BACKGROUND_WAKE: OnceLock<std::sync::Arc<dyn Fn() + Send + Sync>> = OnceLock::new();
    #[cfg(target_os = "android")]
    let _ = BACKGROUND_WAKE.set(cc.android_background_wake.clone());
    let wake = || {
        #[cfg(target_os = "android")]
        if let Some(wake) = BACKGROUND_WAKE.get() { wake(); }
        if let Some(c) = CTX.get() {
            c.request_repaint();
        }
    };

    // Whether song notifications can show here (never on a phone).
    notify::look_up();

    let volume = cc
        .storage
        .and_then(|s| s.get_string("volume"))
        .and_then(|v| v.parse().ok())
        .unwrap_or(0.8f32);
    // The slider is logarithmic unless turned off. A volume saved before that
    // existed was linear: move it to where it sounds the same.
    let log_setting = cc.storage.and_then(|s| s.get_string("log_volume"));
    let log_volume = log_setting.as_deref().is_none_or(|v| v == "1");
    let volume = if log_setting.is_none() { volume.cbrt() } else { volume };
    // Dev hook: YTM_MUTE starts silent and never persists the volume.
    let volume = if std::env::var_os("YTM_MUTE").is_some() { 0.0 } else { volume };

    let device = destination::Destination::parse(&cc.storage.and_then(|s| s.get_string("output_device")).unwrap_or_default());
    // Before the audio engine, which looks for picked network speakers if it may.
    destination::set_allowed(cc.storage.and_then(|s| s.get_string("local_network")).is_some_and(|v| v == "1"));

    let (audio_tx, audio_rx) = unbounded();
    let audio = audio::spawn(volume, log_volume, device, audio_tx, wake);
    #[cfg(target_os = "android")]
    android_media::register_task_audio(audio.clone());

    let data_dir = data_dir();
    let (resp_tx, resp_rx) = unbounded();
    let backend = backend::Backend::new(data_dir, resp_tx, audio.clone(), Arc::new(wake))?;

    egui_extras::install_image_loaders(&ctx);
    ctx.add_bytes_loader(Arc::new(images::HttpImages::new(backend.clone())));

    let (media_tx, media_rx) = unbounded();
    // No window handle: the OS media controls come from souvlaki where it exists.
    let media = Some(media::Media::new(None, media_tx, media::Direct::new(audio.clone()), wake));

    // The animated background needs the GPU context; without it the UI falls back
    // to a flat gradient.
    let shader = std::env::var_os("YTM_NO_SHADER").is_none();
    let bg = {
        #[cfg(not(target_os = "ios"))]
        let bg = match (&cc.gl, &cc.wgpu_render_state) {
            (Some(gl), _) if shader => shader::Background::new(gl).map_err(|e| log::warn!("background shader unavailable: {e:#}")).ok(),
            (_, Some(rs)) if shader => Some(shader::Background::new_wgpu(rs)),
            _ => None,
        };
        // iOS has no GL: the background is wgpu-only there.
        #[cfg(target_os = "ios")]
        let bg = cc.wgpu_render_state.as_ref().filter(|_| shader).map(shader::Background::new_wgpu);
        bg
    };

    Ok(Box::new(MobileApp {
        splash: launch_splash::LaunchSplash::default(),
        #[cfg(any(target_os = "android", target_os = "ios"))]
        network_status: network_path::Debouncer::default(),
        inner: ui::App::new(
            backend,
            audio,
            ui::Channels { resp_rx, audio_rx, media_rx },
            media,
            bg,
            cc.storage,
            language,
        ),
    }))
}

/// The desktop's app with the Android safe area fed in: egui-winit fills
/// `safe_area_insets` itself on iOS, but winit's Android backend leaves it empty,
/// and the desktop UI lays itself out inside `ctx.content_rect()`.
struct MobileApp {
    inner: ui::App,
    splash: launch_splash::LaunchSplash,
    #[cfg(any(target_os = "android", target_os = "ios"))]
    network_status: network_path::Debouncer,
}

impl eframe::App for MobileApp {
    fn clear_color(&self, visuals: &egui::Visuals) -> [f32; 4] {
        if self.splash.initial() {
            launch_splash::BACKGROUND.to_normalized_gamma_f32()
        } else {
            self.inner.clear_color(visuals)
        }
    }

    fn logic(&mut self, ctx: &egui::Context, frame: &mut eframe::Frame) {
        #[cfg(target_os = "android")]
        if android_media::task_closing() { return; }
        #[cfg(any(target_os = "android", target_os = "ios"))]
        if let Some(route) = native_links::take() {
            self.inner.open_mobile_route(ctx, route);
        }
        self.inner.logic(ctx, frame);
    }

    #[cfg(target_os = "android")]
    fn android_background_logic(&mut self, ctx: &egui::Context, now: f64) {
        if android_media::task_closing() { return; }
        self.inner.android_background_media(ctx, now);
    }

    fn raw_input_hook(&mut self, ctx: &egui::Context, raw: &mut egui::RawInput) {
        #[cfg(target_os = "android")]
        if android_media::task_closing() {
            raw.events.clear();
            return;
        }
        // Don't send taps through a black launch screen to invisible content.
        if self.splash.active() {
            raw.events.clear();
        }
        #[cfg(target_os = "ios")]
        if let Some(insets) = ios_insets::insets(ctx) {
            raw.safe_area_insets = Some(insets);
        }
        #[cfg(target_os = "android")]
        {
            raw.safe_area_insets = Some(android_insets::insets(ctx));
        }
        #[cfg(any(target_os = "android", target_os = "ios"))]
        if microphone::quarantine(ctx, raw) {
            // No stale native-sheet input can reach back/swipe/seek or the
            // egui interaction pass, including the dev-input injector.
            return;
        }
        #[cfg(any(target_os = "android", target_os = "ios"))]
        if self.inner.route_song_reorder_touch(ctx,raw) {return;}
        #[cfg(target_os = "android")]
        self.inner.route_system_back(ctx, raw);
        #[cfg(target_os = "ios")]
        if !self.splash.active() {
            self.inner.route_ios_edge_back(ctx, raw);
        }
        self.inner.raw_input_hook(ctx, raw);
    }

    fn ui(&mut self, ui: &mut egui::Ui, frame: &mut eframe::Frame) {
        #[cfg(target_os = "android")]
        if android_media::task_closing() { return; }
        #[cfg(any(target_os = "android", target_os = "ios"))]
        {
            let visible = !self.splash.active()
                && ui.ctx().input(|i| i.viewport().occluded != Some(true));
            let update = self.network_status.poll(visible);
            self.inner.network_available(self.network_status.available());
            self.inner.mobile_update_tick(ui.ctx(), visible, self.network_status.available());
            if let Some(notice) = update.notice {
                self.inner.network_path_changed(
                    notice == network_path::Notice::Restored,
                    ui.ctx().input(|i| i.time),
                );
                ui.ctx().request_repaint();
            }
            if let Some(wait) = update.wait {
                ui.ctx().request_repaint_after(wait);
            }
        }
        let safe = ui.ctx().content_rect();
        let mut content = ui.new_child(egui::UiBuilder::new().max_rect(safe));
        content.set_clip_rect(safe);
        self.inner.ui(&mut content, frame);
        self.splash.paint(ui.ctx());
        #[cfg(target_os = "android")]
        android_back::listen(ui.ctx(), self.inner.handles_system_back(ui.ctx()));
    }

    fn save(&mut self, storage: &mut dyn eframe::Storage) {
        self.inner.save(storage);
    }

    fn persist_egui_memory(&self) -> bool {
        self.inner.persist_egui_memory()
    }

    fn auto_save_interval(&self) -> std::time::Duration {
        self.inner.auto_save_interval()
    }

    #[cfg(not(target_os = "ios"))]
    fn on_exit(&mut self, gl: Option<&eframe::glow::Context>) {
        #[cfg(target_os = "android")]
        android_back::clear();
        self.inner.on_exit(gl);
    }

    #[cfg(target_os = "ios")]
    fn on_exit(&mut self) {
        self.inner.on_exit();
    }
}

fn native_options() -> eframe::NativeOptions {
    let mut options = eframe::NativeOptions {
        renderer: eframe::Renderer::Wgpu,
        viewport: egui::ViewportBuilder::default()
            .with_title("Vyn")
            // The phone draws no window frame; the app's own top row is the title bar.
            .with_decorations(false),
        // Settings live with the rest of the data, as on the desktop.
        persistence_path: Some(data_dir().join("app.ron")),
        // No MSAA/depth/stencil: egui doesn't need them and they cost VRAM.
        multisampling: 0,
        depth_buffer: 0,
        stencil_buffer: 0,
        wgpu_options: renderer::wgpu_options(),
        ..Default::default()
    };
    if let eframe::egui_wgpu::WgpuSetup::CreateNew(setup) = &mut options.wgpu_options.wgpu_setup {
        let defaults = std::sync::Arc::clone(&setup.device_descriptor);
        setup.device_descriptor = std::sync::Arc::new(move |adapter| {
            let mut descriptor = defaults(adapter);
            // Simulator Metal exposes lower limits than desktop WebGPU defaults.
            descriptor.required_limits = descriptor
                .required_limits
                .or_worse_values_from(&adapter.limits());
            descriptor
        });
        setup.power_preference = wgpu::PowerPreference::LowPower;
    }
    options
}

/// Log to a file next to the settings, as the desktop's release builds do: a phone
/// has no console, and the last run's log is kept beside it.
fn init_logging() {
    let mut builder = env_logger::Builder::from_env(
        env_logger::Env::default().default_filter_or(option_env!("YTM_DEFAULT_LOG").unwrap_or("warn,ytm_mobile=info")),
    );
    let data = data_dir();
    let home = directories::BaseDirs::new()
        .map(|dirs| dirs.home_dir().to_string_lossy().into_owned())
        .unwrap_or_default();
    let data_root = data.to_string_lossy().into_owned();
    // Format each complete record before writing it, including stderr fallback.
    builder.format(move |buf, record| {
        use std::io::Write;
        let line = private_log::redact(&record.args().to_string(), &home, &data_root);
        let ts = buf.timestamp_millis();
        writeln!(buf, "[{ts} {} {}] {line}", record.level(), record.target())
    });
    let path = data.join("ytm-rs.log");
    if let Some(dir) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        let _ = std::fs::create_dir_all(dir);
    }
    // The last run's log too: reopening the app after a problem would otherwise wipe it.
    let _ = std::fs::rename(&path, data_dir().join("ytm-rs.prev.log"));
    if let Ok(file) = std::fs::File::create(&path) {
        builder.target(env_logger::Target::Pipe(Box::new(file)));
    }
    builder.init();
    log::info!("mobile {} starting on {}", env!("CARGO_PKG_VERSION"), std::env::consts::OS);
    // Panics in the log too: the default hook only writes to stderr, which a phone
    // app doesn't have, and some panics end the app.
    let default = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        log::error!("thread '{}' {info}", std::thread::current().name().unwrap_or("<unnamed>"));
        default(info);
    }));
}
