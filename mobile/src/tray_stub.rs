//! The tray on mobile: there is no system tray, so `Tray::new` always fails with
//! `Unsupported` and the setting turns itself off with the reason under it, exactly
//! as on a system without an AppIndicator library. The same API as src/tray.rs, so
//! the UI compiles against either.

use std::fmt;

pub enum Cmd {
    Click,
    Toggle,
    PlayPause,
    Next,
    Prev,
    Recognize,
    Quit,
}

/// The tray can't work on this system: the setting turns itself off and says why.
#[derive(Debug)]
pub struct Unsupported(pub String);

impl fmt::Display for Unsupported {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for Unsupported {}

pub struct Tray;

impl Tray {
    pub fn new(_icon: &crate::appicon::Variant, _wake: impl Fn() + Send + Sync + Clone + 'static) -> anyhow::Result<Self> {
        Err(anyhow::Error::new(Unsupported("No system tray on a phone".to_owned())))
    }

    pub fn set_shown(&mut self, _shown: bool) {}

    pub fn set_now(&mut self, _song: Option<(&str, &str)>, _playing: bool) {}
}

pub fn take() -> Vec<Cmd> {
    Vec::new()
}

pub fn interacting() -> bool {
    false
}

pub fn finish_interaction() {}

pub fn double_click_time() -> std::time::Duration {
    std::time::Duration::from_millis(500)
}