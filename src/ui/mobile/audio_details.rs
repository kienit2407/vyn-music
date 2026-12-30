//! Generation-bound audio details for the phone's Now playing UI.

use egui::{Color32, Rect, Ui, pos2, vec2};
use tokio::sync::oneshot::{Receiver, error::TryRecvError};

use super::App;
use crate::{
    audio::RemoteState,
    mobile_audio_details::{Analysis, Quality, Waveform},
    theme,
};

#[derive(Default)]
pub(super) struct State {
    id: String,
    generation: u64,
    want_waveform: bool,
    pending: Option<Receiver<Option<Analysis>>>,
    analysis: Option<Analysis>,
}

impl State {
    fn matches(&self, id: &str, generation: u64) -> bool {
        self.generation == generation && self.id == id
    }

    fn poll(&mut self) {
        let Some(pending) = &mut self.pending else {
            return;
        };
        match pending.try_recv() {
            Ok(result) => {
                self.analysis = result;
                self.pending = None;
            }
            Err(TryRecvError::Closed) => self.pending = None,
            Err(TryRecvError::Empty) => {}
        }
    }
}

impl App {
    fn mobile_audio_available(&self) -> bool {
        !self.jam.guest()
            && !matches!(
                self.audio.remote_state(),
                RemoteState::Connecting | RemoteState::Playing
            )
    }

    pub(super) fn sync_mobile_audio_details(&mut self) {
        self.mobile_audio_details.poll();
        if self.buffering
            || !self.mobile_audio_available()
            || !self.audio.status.started(self.generation)
        {
            return;
        }
        let Some(id) = self.playing_id() else { return };
        let same_track = self.mobile_audio_details.matches(id, self.generation);
        let waveform = self.waveform_seek_bar;
        if same_track && (!waveform || self.mobile_audio_details.want_waveform) {
            return;
        }
        let id = id.to_owned();
        let pending = self
            .backend
            .mobile_audio_details(id.clone(), self.generation, waveform);
        let state = &mut self.mobile_audio_details;
        if !same_track {
            state.analysis = None;
        }
        state.id = id;
        state.generation = self.generation;
        state.want_waveform = waveform;
        state.pending = Some(pending);
    }

    fn current_audio_details(&self, id: &str) -> Option<&Analysis> {
        (self.mobile_audio_available()
            && self.playing_id() == Some(id)
            && self.mobile_audio_details.matches(id, self.generation))
        .then_some(self.mobile_audio_details.analysis.as_ref())
        .flatten()
    }

    pub(super) fn mobile_audio_quality(&self, id: &str) -> Option<&Quality> {
        self.current_audio_details(id)?.quality.as_ref()
    }

    pub(super) fn mobile_waveform(&self, duration: f32) -> Option<&Waveform> {
        if !self.waveform_seek_bar {
            return None;
        }
        let wave = self
            .current_audio_details(self.playing_id()?)?
            .waveform
            .as_ref()?;
        wave.fits(duration).then_some(wave)
    }
}

pub(super) fn paint_waveform(ui: &Ui, wave: &Waveform, rail: Rect, fraction: f32, played: Color32) {
    let count = (rail.width() / 3.3).floor().clamp(1.0, 280.0) as usize;
    let step = rail.width() / count as f32;
    let unplayed = theme::glass(0.33);
    for (i, amplitude) in wave.bars(count).enumerate() {
        let offset = i as f32 + 0.5;
        let center = pos2(rail.left() + offset * step, rail.center().y);
        let height = rail.height().max(2.0 + 20.0 * amplitude);
        let rect = Rect::from_center_size(center, vec2((step - 1.35).max(1.0), height));
        let color = if offset / count as f32 <= fraction {
            played
        } else {
            unplayed
        };
        ui.painter().rect_filled(rect, 1.0, color);
    }
}

