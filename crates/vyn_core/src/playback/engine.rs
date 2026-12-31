//! Deterministic single-owner playback state machine.
//! Zero GUI imports, zero network calls, zero process-global state.

use std::collections::VecDeque;

use crate::hidden::Hidden;
use crate::model::Track;
use crate::queue::{Queue, QueueFill, QueueList, RadioSnapshot, Repeat};
use crate::session::{RestoreDisposition, Session};

use super::ab_loop::{AB_LOOP_COOLDOWN_MS, AbLoop, loop_latest_ms};
use super::radio::{RadioNotice, RadioQueueDecision};
use super::types::{
    AppLifecycleEvent, AudioCallback, AudioOutput, Clock, Command, CommandAck, CommandEnvelope,
    CoreEvent, MediaVariant, OwnerLifecycle, PlaybackError, PlaybackSnapshot, PlaybackState,
    QueueItemView, QueueSnapshot, RejectReason, SessionPersistence, SleepTimer,
};

const MAX_SEEN_CMD_IDS: usize = 256;
const MIN_RATE: f32 = 0.25;
const MAX_RATE: f32 = 4.0;
const MAX_CROSSFADE_MS: u64 = 15_000;
const SEEK_TIMEOUT_MS: u64 = 8_000;

#[derive(Clone, Copy, Debug)]
struct PendingSeek {
    generation: u64,
    token: u64,
    at_ms: u64,
    issued_ms: u64,
}

/// Result of handling one command on the single owner.
#[derive(Debug)]
pub struct StepOutput {
    pub ack: CommandAck,
    pub events: Vec<CoreEvent>,
}

/// Single authoritative owner of playback, queue, lifecycle, and session persistence.
pub struct PlaybackEngine<C: Clock, A: AudioOutput, S: SessionPersistence> {
    clock: C,
    audio: A,
    store: S,
    lifecycle: OwnerLifecycle,
    restored: bool,
    revision: u64,
    generation: u64,
    audio_loaded_generation: Option<u64>,
    track_epoch: u64,
    seek_token: u64,
    eof_handled_generation: Option<u64>,
    queue: Queue,
    queue_list: Option<QueueList>,
    pending_radio: Option<RadioNotice<RadioSnapshot>>,
    hidden: Hidden,
    state: PlaybackState,
    playing_as: Option<Track>,
    variant: MediaVariant,
    position_ms: u64,
    duration_ms: u64,
    pending_seek: Option<PendingSeek>,
    listened_at: u64,
    rate: f32,
    volume: f32,
    crossfade_ms: u64,
    ab_loop: Option<AbLoop>,
    ab_last_seek_mono_ms: Option<u64>,
    sleep_timer: SleepTimer,
    artwork_revision: u64,
    artwork_ref: Option<String>,
    ui_attached: bool,
    was_playing_before_interruption: bool,
    #[cfg(feature = "mobile-queue")]
    mobile_closed: bool,
    last_error: Option<PlaybackError>,
    seen_cmd_ids: VecDeque<u64>,
    session_dirty: bool,
}

impl<C: Clock, A: AudioOutput, S: SessionPersistence> PlaybackEngine<C, A, S> {
    pub fn new(clock: C, audio: A, store: S) -> Self {
        Self {
            clock,
            audio,
            store,
            lifecycle: OwnerLifecycle::Created,
            restored: false,
            revision: 0,
            generation: 0,
            audio_loaded_generation: None,
            track_epoch: 0,
            seek_token: 0,
            eof_handled_generation: None,
            queue: Queue::new(Repeat::Off),
            queue_list: None,
            pending_radio: None,
            hidden: Hidden::default(),
            state: PlaybackState::Idle,
            playing_as: None,
            variant: MediaVariant::Music,
            position_ms: 0,
            duration_ms: 0,
            pending_seek: None,
            listened_at: 0,
            rate: 1.0,
            volume: 0.8,
            crossfade_ms: 0,
            ab_loop: None,
            ab_last_seek_mono_ms: None,
            sleep_timer: SleepTimer::Off,
            artwork_revision: 0,
            artwork_ref: None,
            ui_attached: true,
            was_playing_before_interruption: false,
            #[cfg(feature = "mobile-queue")]
            mobile_closed: false,
            last_error: None,
            seen_cmd_ids: VecDeque::with_capacity(MAX_SEEN_CMD_IDS),
            session_dirty: false,
        }
    }

    pub fn lifecycle(&self) -> OwnerLifecycle {
        self.lifecycle
    }

    pub fn revision(&self) -> u64 {
        self.revision
    }

    pub fn generation(&self) -> u64 {
        self.generation
    }

    pub fn audio(&self) -> &A {
        &self.audio
    }

    pub fn audio_mut(&mut self) -> &mut A {
        &mut self.audio
    }

    pub fn store(&self) -> &S {
        &self.store
    }

    pub fn hidden_mut(&mut self) -> &mut Hidden {
        &mut self.hidden
    }

    pub fn set_hide_explicit(&mut self, hide: bool) {
        self.queue.hide_explicit = hide;
    }

    pub fn playback_snapshot(&self) -> PlaybackSnapshot {
        let now = self.clock.now_monotonic_ms();
        let position_ms = self.effective_position_ms(now);
        PlaybackSnapshot {
            revision: self.revision,
            lifecycle: self.lifecycle,
            generation: self.generation,
            track_epoch: self.track_epoch,
            state: self.state,
            current_index: self.queue.index,
            current_track: self.queue.current().cloned(),
            playing_as: self.playing_as.clone(),
            variant: self.variant,
            position_ms,
            duration_ms: self.duration_ms,
            observed_monotonic_ms: now,
            rate: self.rate,
            volume: self.volume,
            repeat: self.queue.repeat,
            shuffled: self.queue.shuffled(),
            ab_loop: self.active_ab_loop().cloned(),
            sleep_timer: self.sleep_timer,
            artwork_revision: self.artwork_revision,
            artwork_ref: self.artwork_ref.clone(),
            ui_attached: self.ui_attached,
            last_error: self.last_error,
        }
    }

    pub fn queue_snapshot(&self) -> QueueSnapshot {
        QueueSnapshot {
            revision: self.revision,
            current_index: self.queue.index,
            repeat: self.queue.repeat,
            shuffled: self.queue.shuffled(),
            items: self
                .queue
                .entries
                .iter()
                .enumerate()
                .map(|(index, entry)| QueueItemView {
                    index,
                    track_id: entry.track.id.clone(),
                    title: entry.track.title.clone(),
                    jam_occurrence_id: entry.jam_id().map(str::to_owned),
                })
                .collect(),
        }
    }

    /// Execute one command envelope synchronously on the owner.
    pub fn handle(&mut self, envelope: CommandEnvelope) -> StepOutput {
        match self.lifecycle {
            OwnerLifecycle::Closing => {
                return self.reject(RejectReason::OwnerClosing);
            }
            OwnerLifecycle::Closed => {
                return self.reject(RejectReason::OwnerClosed);
            }
            OwnerLifecycle::Created | OwnerLifecycle::Active => {}
        }

        if envelope.cmd_id != 0 && self.seen_cmd_ids.contains(&envelope.cmd_id) {
            return StepOutput {
                ack: CommandAck::Duplicate {
                    revision: self.revision,
                },
                events: Vec::new(),
            };
        }

        if let Some(expected) = envelope.expected_revision
            && expected != self.revision
        {
            return self.reject(RejectReason::StaleRevision {
                current: self.revision,
            });
        }

        // Commands that require Active lifecycle (only Initialize, RestoreSession, and
        // platform Lifecycle notifications are accepted while Created).
        if self.lifecycle == OwnerLifecycle::Created
            && !matches!(
                envelope.command,
                Command::Initialize | Command::RestoreSession | Command::Lifecycle(_)
            )
        {
            return self.reject(RejectReason::NotInitialized);
        }

        let mut events = Vec::new();
        let outcome = match envelope.command {
            Command::Initialize => self.cmd_initialize(&mut events),
            Command::RestoreSession => self.cmd_restore_session(&mut events),
            Command::PlayTracks {
                tracks,
                start_index,
                list,
            } => self.cmd_play_tracks(tracks, start_index, list, &mut events),
            Command::PlayTracksFilling {
                tracks,
                start_index,
                list,
                fill_id,
                load_id,
                shuffled,
            } => self.cmd_play_tracks_filling(
                tracks,
                start_index,
                list,
                fill_id,
                load_id,
                shuffled,
                &mut events,
            ),
            Command::AppendFillPage {
                fill_id,
                load_id,
                tracks,
                more,
            } => self.cmd_append_fill_page(fill_id, load_id, tracks, more, &mut events),
            Command::StartRadio {
                ask_id,
                seed,
                keep_current,
            } => self.cmd_start_radio(ask_id, seed, keep_current, &mut events),
            Command::ApplyRadio {
                ask_id,
                seed,
                tracks,
            } => self.cmd_apply_radio(ask_id, seed, tracks, &mut events),
            Command::FailRadio { ask_id } => self.cmd_fail_radio(ask_id),
            Command::Play => self.cmd_play(&mut events),
            Command::Pause => self.cmd_pause(true, &mut events),
            Command::TogglePlayPause => self.cmd_toggle(&mut events),
            Command::Seek { position_ms } => self.cmd_seek(position_ms, &mut events),
            Command::Next => self.cmd_next(&mut events),
            Command::Previous => self.cmd_previous(&mut events),
            Command::JumpToIndex { index } => self.cmd_jump_to(index, &mut events),
            Command::QueueNext { track } => self.cmd_queue_next(track, &mut events),
            Command::AddToQueue { track } => self.cmd_add_to_queue(track, &mut events),
            Command::MoveTrack { from, gap } => self.cmd_move_track(from, gap, &mut events),
            Command::RemoveTrack { index } => self.cmd_remove_track(index, &mut events),
            Command::SetRepeat { repeat } => self.cmd_set_repeat(repeat, &mut events),
            Command::ToggleShuffle => self.cmd_toggle_shuffle(&mut events),
            #[cfg(feature = "mobile-queue")]
            Command::SetMobileShuffle { mode, seed } => {
                self.cmd_set_mobile_shuffle(mode, seed, &mut events)
            }
            Command::SetVolume { volume } => self.cmd_set_volume(volume, &mut events),
            Command::SetRate { rate } => self.cmd_set_rate(rate, &mut events),
            Command::SetCrossfadeMs { crossfade_ms } => {
                self.cmd_set_crossfade_ms(crossfade_ms, &mut events)
            }
            Command::SetAbLoopStart { position_ms } => {
                self.cmd_set_ab_loop_start(position_ms, &mut events)
            }
            Command::SetAbLoopEnd { position_ms } => {
                self.cmd_set_ab_loop_end(position_ms, &mut events)
            }
            Command::ClearAbLoop => self.cmd_clear_ab_loop(&mut events),
            Command::SetSleepTimer { timer } => self.cmd_set_sleep_timer(timer, &mut events),
            Command::Tick => self.cmd_tick(&mut events),
            Command::SetMediaVariant {
                variant,
                alternate_track,
                offset_ms,
            } => self.cmd_set_media_variant(variant, alternate_track, offset_ms, &mut events),
            Command::SaveSession => self.cmd_save_session(),
            Command::Lifecycle(event) => self.cmd_lifecycle(event, &mut events),
            Command::Callback(cb) => self.cmd_callback(cb, &mut events),
        };

        match outcome {
            Ok(()) => {
                // Record cmd_id only for succeeded commands so transient failures can be retried.
                if envelope.cmd_id != 0 {
                    self.record_cmd_id(envelope.cmd_id);
                }
                StepOutput {
                    ack: CommandAck::Accepted {
                        revision: self.revision,
                        generation: self.generation,
                    },
                    events,
                }
            }
            Err(reason) => StepOutput {
                ack: CommandAck::Rejected {
                    reason,
                    revision: self.revision,
                },
                events,
            },
        }
    }

    /// Idempotent owner teardown:
    /// 1) Mark Closing so no new commands/loads can start.
    /// 2) Persist final session atomically if dirty/present.
    /// 3) Stop active audio generation (if loaded), bump generation, shut down audio backend.
    /// 4) Mark Closed and ALWAYS return `Playback(Closed)` + `ShutdownComplete` events even if
    ///    final persistence failed, so callers can notify subscribers before returning the error.
    pub fn shutdown(&mut self) -> (Vec<CoreEvent>, Result<(), PlaybackError>) {
        if self.lifecycle == OwnerLifecycle::Closed {
            return (Vec::new(), Ok(()));
        }
        self.lifecycle = OwnerLifecycle::Closing;
        self.pending_seek = None;
        self.pending_radio = None;
        self.ab_loop = None;
        self.ab_last_seek_mono_ms = None;
        self.sleep_timer = SleepTimer::Off;
        self.was_playing_before_interruption = false;

        let persist_result = self.persist_current_session();

        self.stop_loaded_audio_and_fence();
        self.audio.shutdown();

        if matches!(
            self.state,
            PlaybackState::Playing | PlaybackState::Buffering
        ) {
            self.state = PlaybackState::Paused;
        }
        self.lifecycle = OwnerLifecycle::Closed;
        self.bump_revision();

        let events = vec![
            CoreEvent::Playback(self.playback_snapshot()),
            CoreEvent::ShutdownComplete {
                revision: self.revision,
            },
        ];

        (events, persist_result.map_err(PlaybackError::Storage))
    }

    fn stop_loaded_audio_and_fence(&mut self) {
        if let Some(loaded) = self.audio_loaded_generation.take() {
            self.audio.stop(loaded);
        }
        self.generation = self.generation.wrapping_add(1);
    }

    fn cmd_initialize(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        if self.lifecycle == OwnerLifecycle::Active {
            return Ok(());
        }
        self.lifecycle = OwnerLifecycle::Active;
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        Ok(())
    }

    fn cmd_restore_session(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        // Idempotent restore: never overwrite live playback state on repeated or late calls.
        if self.restored {
            if self.lifecycle == OwnerLifecycle::Created {
                self.lifecycle = OwnerLifecycle::Active;
            }
            return Ok(());
        }
        let loaded = self
            .store
            .load_session()
            .map_err(RejectReason::StorageFailed)?;
        if self.lifecycle == OwnerLifecycle::Created {
            self.lifecycle = OwnerLifecycle::Active;
        }
        self.restored = true;
        let Some(session) = loaded else {
            self.bump_revision();
            events.push(CoreEvent::Playback(self.playback_snapshot()));
            events.push(CoreEvent::Queue(self.queue_snapshot()));
            return Ok(());
        };
        let disposition = session.restore_disposition(self.queue.hide_explicit);
        if disposition == RestoreDisposition::Ignore {
            self.bump_revision();
            events.push(CoreEvent::Playback(self.playback_snapshot()));
            events.push(CoreEvent::Queue(self.queue_snapshot()));
            return Ok(());
        }
        let Some(track) = session.queue.get(session.index).cloned() else {
            return Ok(());
        };
        self.queue.adopt_session(
            session.queue,
            session.index,
            session.unshuffled,
            session.queue_radio_rows,
            session.queue_manual_rows,
            session.queue_joined_ids,
        );
        self.queue_list = session.list;
        self.queue.restore_mixed(session.mixed);
        #[cfg(feature = "mobile-queue")]
        self.queue
            .restore_mobile_shuffle(session.mobile_shuffle_mode, session.mobile_shuffle_pins);
        self.listened_at = session.listened_at;

        if disposition == RestoreDisposition::QueueOnlyClosed {
            self.queue.index = None;
            self.state = PlaybackState::Idle;
            self.position_ms = 0;
            self.duration_ms = 0;
            self.playing_as = None;
            self.variant = MediaVariant::Music;
            #[cfg(feature = "mobile-queue")]
            {
                self.mobile_closed = true;
            }
        } else {
            let shown = session.playing_as.clone().unwrap_or(track);
            self.playing_as = session.playing_as;
            self.variant = if shown.has_video() {
                MediaVariant::Video
            } else {
                MediaVariant::Music
            };
            self.duration_ms = shown
                .duration
                .map_or(session.duration_ms, |d| u64::from(d) * 1000);
            self.position_ms = session.position_ms;
            // Restoring a session MUST NEVER auto-start audio.
            self.state = PlaybackState::Paused;
            self.track_epoch = self.track_epoch.wrapping_add(1);
            self.artwork_revision = 0;
            self.artwork_ref = None;
            #[cfg(feature = "mobile-queue")]
            {
                self.mobile_closed = false;
            }
        }

        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        Ok(())
    }

    fn cmd_play_tracks(
        &mut self,
        tracks: Vec<Track>,
        start_index: usize,
        list: Option<QueueList>,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if !self.queue.replace(tracks, start_index, None) {
            return Err(RejectReason::EmptyQueue);
        }
        // Live playback takes ownership; a late RestoreSession must not clobber it.
        self.restored = true;
        self.pending_radio = None;
        self.queue_list = list;
        self.playing_as = None;
        self.variant = MediaVariant::Music;
        self.start_current_track(0, true, events)?;
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    fn cmd_play_tracks_filling(
        &mut self,
        tracks: Vec<Track>,
        start_index: usize,
        list: Option<QueueList>,
        fill_id: String,
        load_id: u64,
        shuffled: bool,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let fill = Some(QueueFill {
            id: fill_id,
            load: load_id,
            ran_out: false,
        });
        let ok = if shuffled {
            self.queue.replace_shuffled(tracks, fill)
        } else {
            self.queue.replace(tracks, start_index, fill)
        };
        if !ok {
            return Err(RejectReason::EmptyQueue);
        }
        self.restored = true;
        self.pending_radio = None;
        self.queue_list = list;
        self.playing_as = None;
        self.variant = MediaVariant::Music;
        self.start_current_track(0, true, events)?;
        Ok(())
    }

    fn cmd_append_fill_page(
        &mut self,
        fill_id: String,
        load_id: u64,
        tracks: Vec<Track>,
        more: bool,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let waiting_for_fill =
            self.state == PlaybackState::Buffering && self.audio_loaded_generation.is_none();
        let Some(filled) = self.queue.fill_from(&fill_id, load_id, tracks, more, true) else {
            // Stale fill_id or load_id: ignore safely without mutating the live queue.
            return Ok(());
        };
        self.session_dirty = true;
        if filled.ran_out && waiting_for_fill {
            if self.queue.advance_past(&self.hidden) {
                self.playing_as = None;
                self.variant = MediaVariant::Music;
                return self.start_current_track(0, true, events);
            }
            if !more {
                // Final page arrived empty while waiting at end (fill_from already cleared fill,
                // so advance_past above already handled Repeat::All if eligible).
                self.audio_loaded_generation = None;
                self.state = PlaybackState::Ended;
                self.position_ms = self.duration_ms;
                self.bump_revision();
                events.push(CoreEvent::Queue(self.queue_snapshot()));
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                return Ok(());
            }
        }
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        Ok(())
    }

    fn cmd_start_radio(
        &mut self,
        ask_id: u64,
        seed: Track,
        keep_current: bool,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if self.queue.hide_explicit && seed.explicit {
            return Err(RejectReason::InvalidArgument);
        }
        let active_keepable = matches!(self.state, PlaybackState::Playing | PlaybackState::Paused)
            || (self.state == PlaybackState::Buffering
                && self.audio_loaded_generation == Some(self.generation));
        let same_current = keep_current
            && active_keepable
            && self.queue.current().is_some_and(|cur| cur.id == seed.id);
        if same_current {
            // Keep the playing/paused song running uninterrupted: do NOT restart audio or bump gen.
            self.pending_radio = Some(RadioNotice {
                ask: ask_id,
                generation: self.generation,
                seed: seed.id,
                deferred: Some(self.queue.radio_snapshot()),
            });
            return Ok(());
        }
        if !self.queue.replace(vec![seed.clone()], 0, None) {
            return Err(RejectReason::EmptyQueue);
        }
        self.restored = true;
        self.queue_list = None;
        self.playing_as = None;
        self.variant = MediaVariant::Music;
        self.start_current_track(0, true, events)?;
        self.pending_radio = Some(RadioNotice {
            ask: ask_id,
            generation: self.generation,
            seed: seed.id,
            deferred: None,
        });
        Ok(())
    }

    fn cmd_apply_radio(
        &mut self,
        ask_id: u64,
        seed: String,
        tracks: Vec<Track>,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let current_id = self.queue.current().map(|t| t.id.as_str());
        let pending_ask = self.pending_radio.as_ref().map(|n| n.ask);
        let matches = self.pending_radio.as_ref().is_some_and(|notice| {
            notice.matches(
                ask_id,
                pending_ask,
                self.generation,
                current_id,
                Some(&seed),
            )
        });
        if !matches {
            return Ok(());
        }
        let notice = self.pending_radio.take().expect("matched pending radio");
        // Radio tracks are always `elsewhere`, so filter via hidden.hides (song OR artist)
        // and deduplicate IDs within the incoming batch before evaluating eligibility.
        let mut seen = std::collections::HashSet::new();
        let eligible_tracks: Vec<Track> = tracks
            .into_iter()
            .filter(|t| {
                t.id != seed
                    && !(self.queue.hide_explicit && t.explicit)
                    && !self.hidden.hides(t)
                    && seen.insert(t.id.clone())
            })
            .collect();
        let has_eligible = !eligible_tracks.is_empty();
        let current_snapshot = self.queue.radio_snapshot();
        match notice.decision(|| current_snapshot, has_eligible) {
            RadioQueueDecision::Changed | RadioQueueDecision::Empty => {
                // Preserve the listener's queue untouched.
                Ok(())
            }
            RadioQueueDecision::Replace => {
                // Same-current radio succeeded on unchanged queue: replace upcoming without
                // restarting audio or bumping generation.
                self.queue.keep_current();
                self.queue_list = None;
                let was_at_end = self.queue.add_radio(&seed, eligible_tracks);
                self.session_dirty = true;
                if was_at_end
                    && self.state == PlaybackState::Ended
                    && self.queue.advance_past(&self.hidden)
                {
                    self.playing_as = None;
                    self.variant = MediaVariant::Music;
                    return self.start_current_track(0, true, events);
                }
                self.bump_revision();
                events.push(CoreEvent::Queue(self.queue_snapshot()));
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            RadioQueueDecision::Append => {
                if !has_eligible {
                    return Ok(());
                }
                let before_len = self.queue.entries.len();
                let was_at_end = self.queue.add_radio(&seed, eligible_tracks);
                if self.queue.entries.len() == before_len {
                    return Ok(());
                }
                self.session_dirty = true;
                if was_at_end
                    && self.state == PlaybackState::Ended
                    && self.queue.advance_past(&self.hidden)
                {
                    self.playing_as = None;
                    self.variant = MediaVariant::Music;
                    return self.start_current_track(0, true, events);
                }
                self.bump_revision();
                events.push(CoreEvent::Queue(self.queue_snapshot()));
                Ok(())
            }
        }
    }

    fn cmd_fail_radio(&mut self, ask_id: u64) -> Result<(), RejectReason> {
        if self
            .pending_radio
            .as_ref()
            .is_some_and(|notice| notice.ask == ask_id)
        {
            self.pending_radio = None;
        }
        Ok(())
    }

    fn cmd_play(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        if self.queue.current().is_none() {
            return Err(RejectReason::EmptyQueue);
        }
        self.restored = true;
        match self.state {
            PlaybackState::Playing | PlaybackState::Buffering => Ok(()),
            PlaybackState::Paused if self.audio_loaded_generation == Some(self.generation) => {
                self.audio
                    .resume(self.generation)
                    .map_err(RejectReason::AudioFailed)?;
                self.state = PlaybackState::Playing;
                self.last_error = None;
                self.was_playing_before_interruption = false;
                self.listened_at = self.clock.now_unix_secs();
                #[cfg(feature = "mobile-queue")]
                {
                    self.mobile_closed = false;
                }
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            PlaybackState::Paused | PlaybackState::Idle | PlaybackState::Error => {
                let at = self.position_ms;
                self.start_current_track(at, false, events)
            }
            PlaybackState::Ended => self.start_current_track(0, false, events),
        }
    }

    fn cmd_pause(
        &mut self,
        clear_interruption_intent: bool,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if clear_interruption_intent {
            self.was_playing_before_interruption = false;
        }
        match self.state {
            PlaybackState::Playing => {
                self.audio
                    .pause(self.generation)
                    .map_err(RejectReason::AudioFailed)?;
                self.state = PlaybackState::Paused;
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            PlaybackState::Buffering => {
                // Cancel in-flight buffering or waiting-for-fill so neither a late Started nor
                // a late AppendFillPage can auto-start while paused.
                self.queue.started();
                self.stop_loaded_audio_and_fence();
                self.pending_seek = None;
                self.state = PlaybackState::Paused;
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            _ => Ok(()),
        }
    }

    fn cmd_toggle(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        match self.state {
            PlaybackState::Playing | PlaybackState::Buffering => self.cmd_pause(true, events),
            _ => self.cmd_play(events),
        }
    }

    fn cmd_seek(
        &mut self,
        position_ms: u64,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if self.queue.current().is_none() {
            return Err(RejectReason::EmptyQueue);
        }
        let clamped = if self.duration_ms > 0 {
            position_ms.min(self.duration_ms)
        } else {
            position_ms
        };
        let waiting_for_fill = self.state == PlaybackState::Buffering
            && self.audio_loaded_generation.is_none()
            && self.queue.fill.as_ref().is_some_and(|f| f.ran_out);
        let next_state = if self.state == PlaybackState::Ended || waiting_for_fill {
            // Seeking out of Ended or waiting-for-fill parks at the sought position.
            if waiting_for_fill {
                self.queue.started();
            }
            PlaybackState::Paused
        } else {
            self.state
        };

        if self.audio_loaded_generation == Some(self.generation)
            && matches!(
                next_state,
                PlaybackState::Playing | PlaybackState::Buffering | PlaybackState::Paused
            )
        {
            let token = self.seek_token.wrapping_add(1);
            // Call backend before mutating state so SeekUnsupported leaves state untouched.
            self.audio
                .seek(self.generation, token, clamped)
                .map_err(RejectReason::AudioFailed)?;
            self.seek_token = token;
            let now = self.clock.now_monotonic_ms();
            self.pending_seek = Some(PendingSeek {
                generation: self.generation,
                token,
                at_ms: clamped,
                issued_ms: now,
            });
        }

        self.state = next_state;
        self.position_ms = clamped;
        self.session_dirty = true;

        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_next(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        if self.queue.current().is_none() {
            return Err(RejectReason::EmptyQueue);
        }
        let prev_ran_out = self.queue.fill.as_ref().map(|f| f.ran_out);
        if !self.queue.advance_past(&self.hidden) {
            // Never leak `fill.ran_out = true` on a rejected Next command.
            if let (Some(fill), Some(prev)) = (&mut self.queue.fill, prev_ran_out) {
                fill.ran_out = prev;
            }
            return Err(RejectReason::InvalidIndex);
        }
        self.playing_as = None;
        self.variant = MediaVariant::Music;
        self.start_current_track(0, true, events)
    }

    fn cmd_previous(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        if self.queue.current().is_none() {
            return Err(RejectReason::EmptyQueue);
        }
        if !self.queue.back_past(&self.hidden) {
            return self.start_current_track(0, false, events);
        }
        self.playing_as = None;
        self.variant = MediaVariant::Music;
        self.start_current_track(0, true, events)
    }

    fn cmd_jump_to(
        &mut self,
        index: usize,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if index >= self.queue.entries.len() {
            return Err(RejectReason::InvalidIndex);
        }
        self.restored = true;
        self.queue.index = Some(index);
        self.playing_as = None;
        self.variant = MediaVariant::Music;
        self.start_current_track(0, true, events)
    }

    fn cmd_queue_next(
        &mut self,
        track: Track,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if self.queue.hide_explicit && track.explicit {
            return Err(RejectReason::InvalidArgument);
        }
        self.restored = true;
        if self.queue.entries.is_empty() {
            return self.cmd_play_tracks(vec![track], 0, None, events);
        }
        let started_from_idle = self.queue.play_next(track);
        self.session_dirty = true;
        if started_from_idle {
            self.playing_as = None;
            self.variant = MediaVariant::Music;
            return self.start_current_track(0, true, events);
        }
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        Ok(())
    }

    fn cmd_add_to_queue(
        &mut self,
        track: Track,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if self.queue.hide_explicit && track.explicit {
            return Err(RejectReason::InvalidArgument);
        }
        self.restored = true;
        if self.queue.entries.is_empty() {
            return self.cmd_play_tracks(vec![track], 0, None, events);
        }
        let started_from_idle = self.queue.enqueue(track);
        self.session_dirty = true;
        if started_from_idle {
            self.playing_as = None;
            self.variant = MediaVariant::Music;
            return self.start_current_track(0, true, events);
        }
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        Ok(())
    }

    fn cmd_move_track(
        &mut self,
        from: usize,
        gap: usize,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if !self.queue.move_track(from, gap) {
            return Err(RejectReason::InvalidIndex);
        }
        self.session_dirty = true;
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_remove_track(
        &mut self,
        index: usize,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if index >= self.queue.entries.len() {
            return Err(RejectReason::InvalidIndex);
        }
        let removing_current = self.queue.index == Some(index);
        if removing_current {
            if !self.queue.remove_current() {
                return Err(RejectReason::InvalidIndex);
            }
            self.session_dirty = true;
            self.playing_as = None;
            self.variant = MediaVariant::Music;
            if self.queue.current().is_some() {
                return self.start_current_track(0, true, events);
            }
            // Removed the last track: stop audio, fence callbacks, clear track/artwork/fill state.
            self.stop_loaded_audio_and_fence();
            self.queue.fill = None;
            self.pending_radio = None;
            self.ab_loop = None;
            self.ab_last_seek_mono_ms = None;
            self.track_epoch = self.track_epoch.wrapping_add(1);
            self.artwork_revision = 0;
            self.artwork_ref = None;
            self.pending_seek = None;
            self.eof_handled_generation = None;
            self.state = PlaybackState::Idle;
            self.position_ms = 0;
            self.duration_ms = 0;
            self.last_error = None;
            self.bump_revision();
            events.push(CoreEvent::Queue(self.queue_snapshot()));
            events.push(CoreEvent::Playback(self.playback_snapshot()));
            return Ok(());
        }
        if self.queue.remove(index).is_none() {
            return Err(RejectReason::InvalidIndex);
        }
        self.session_dirty = true;
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_set_repeat(
        &mut self,
        repeat: Repeat,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        self.queue.repeat = repeat;
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        Ok(())
    }

    fn cmd_toggle_shuffle(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        if self.queue.entries.is_empty() {
            return Err(RejectReason::EmptyQueue);
        }
        self.queue.toggle_shuffle();
        self.session_dirty = true;
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    #[cfg(feature = "mobile-queue")]
    fn cmd_set_mobile_shuffle(
        &mut self,
        mode: crate::queue::MobileShuffle,
        seed: u64,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if self.queue.entries.is_empty() {
            return Err(RejectReason::EmptyQueue);
        }
        self.queue.set_mobile_shuffle(mode, false, seed);
        self.session_dirty = true;
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_set_volume(
        &mut self,
        volume: f32,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        if !volume.is_finite() {
            return Err(RejectReason::InvalidArgument);
        }
        let clamped = volume.clamp(0.0, 1.0);
        self.volume = clamped;
        self.audio.set_volume(clamped);
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_set_rate(&mut self, rate: f32, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        if !rate.is_finite() || !(MIN_RATE..=MAX_RATE).contains(&rate) {
            return Err(RejectReason::InvalidArgument);
        }
        self.rate = rate;
        self.audio.set_rate(rate);
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_set_crossfade_ms(
        &mut self,
        crossfade_ms: u64,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        self.crossfade_ms = crossfade_ms.min(MAX_CROSSFADE_MS);
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn heard_track_id(&self) -> Option<&str> {
        self.playing_as
            .as_ref()
            .or_else(|| self.queue.current())
            .map(|t| t.id.as_str())
    }

    fn active_ab_loop(&self) -> Option<&AbLoop> {
        let heard = self.heard_track_id()?;
        self.ab_loop.as_ref().filter(|l| l.track_id == heard)
    }

    fn active_ab_stretch(&self) -> Option<(u64, u64)> {
        let l = self.active_ab_loop()?;
        let latest = loop_latest_ms(self.duration_ms, self.rate, self.crossfade_ms);
        l.active_stretch(latest)
    }

    fn cmd_set_ab_loop_start(
        &mut self,
        position_ms: u64,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let Some(heard_id) = self.heard_track_id().map(str::to_owned) else {
            return Err(RejectReason::EmptyQueue);
        };
        let clamped = if self.duration_ms > 0 {
            position_ms.min(self.duration_ms)
        } else {
            position_ms
        };
        let prev_loop = self.ab_loop.clone();
        let entry = match &mut self.ab_loop {
            Some(existing) if existing.track_id == heard_id => existing,
            slot => slot.insert(AbLoop::new(heard_id)),
        };
        entry.set_start(clamped);
        let start = entry.start_ms;
        if let Err(err) = self.cmd_seek(start, events) {
            self.ab_loop = prev_loop;
            return Err(err);
        }
        self.ab_last_seek_mono_ms = Some(self.clock.now_monotonic_ms());
        Ok(())
    }

    fn cmd_set_ab_loop_end(
        &mut self,
        position_ms: u64,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let Some(heard_id) = self.heard_track_id().map(str::to_owned) else {
            return Err(RejectReason::EmptyQueue);
        };
        let latest = loop_latest_ms(self.duration_ms, self.rate, self.crossfade_ms);
        let prev_loop = self.ab_loop.clone();
        let changed = {
            let entry = match &mut self.ab_loop {
                Some(existing) if existing.track_id == heard_id => existing,
                slot => slot.insert(AbLoop::new(heard_id)),
            };
            entry.set_end(position_ms, latest)
        };
        if !changed {
            self.ab_loop = prev_loop;
            return Err(RejectReason::InvalidArgument);
        }
        let now = self.clock.now_monotonic_ms();
        let cur_pos = self.effective_position_ms(now);
        if let Some((start, end)) = self.active_ab_stretch()
            && cur_pos >= end
        {
            if let Err(err) = self.cmd_seek(start, events) {
                self.ab_loop = prev_loop;
                return Err(err);
            }
            self.ab_last_seek_mono_ms = Some(now);
            return Ok(());
        }
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_clear_ab_loop(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        if self.ab_loop.is_none() {
            return Ok(());
        }
        self.ab_loop = None;
        self.ab_last_seek_mono_ms = None;
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_set_sleep_timer(
        &mut self,
        timer: SleepTimer,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let prev = self.sleep_timer;
        self.sleep_timer = timer;
        match self.check_sleep_deadline(events) {
            Ok(true) => return Ok(()),
            Ok(false) => {}
            Err(err) => {
                self.sleep_timer = prev;
                return Err(err);
            }
        }
        self.bump_revision();
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_tick(&mut self, events: &mut Vec<CoreEvent>) -> Result<(), RejectReason> {
        let _ = self.check_sleep_deadline(events)?;
        Ok(())
    }

    /// Fire `SleepTimer::AtMonotonicMs` if its deadline has elapsed.
    /// Returns `Ok(true)` if the timer fired and emitted its updated snapshot.
    /// Restores the armed timer if `audio.pause` fails so subsequent ticks retry cleanly.
    fn check_sleep_deadline(&mut self, events: &mut Vec<CoreEvent>) -> Result<bool, RejectReason> {
        let SleepTimer::AtMonotonicMs(deadline) = self.sleep_timer else {
            return Ok(false);
        };
        if self.clock.now_monotonic_ms() < deadline {
            return Ok(false);
        }
        let prev_timer = self.sleep_timer;
        self.sleep_timer = SleepTimer::Off;
        if matches!(
            self.state,
            PlaybackState::Playing | PlaybackState::Buffering
        ) {
            if let Err(err) = self.cmd_pause(true, events) {
                self.sleep_timer = prev_timer;
                return Err(err);
            }
        } else {
            // Clear interruption resume intent so an expired sleep timer never auto-resumes.
            self.was_playing_before_interruption = false;
            self.bump_revision();
            events.push(CoreEvent::Playback(self.playback_snapshot()));
        }
        Ok(true)
    }

    /// Sleep timer reached at song end (`EndOfTrack` or elapsed `AtMonotonicMs`):
    /// clear timer, advance or stay on Repeat::One, and park paused at 0ms without starting audio.
    fn finish_sleep_at_song_end(
        &mut self,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        self.sleep_timer = SleepTimer::Off;
        self.ab_loop = None;
        self.ab_last_seek_mono_ms = None;
        self.pending_radio = None;
        self.was_playing_before_interruption = false;
        self.stop_loaded_audio_and_fence();
        self.pending_seek = None;
        let advanced =
            !self.queue.repeats_one(&self.hidden) && self.queue.advance_past(&self.hidden);
        if !advanced {
            // Never leave fill.ran_out waiting while asleep.
            self.queue.started();
        }
        if advanced {
            self.playing_as = None;
            self.variant = MediaVariant::Music;
        }
        if let Some(track) = self.queue.current().cloned() {
            if advanced {
                self.track_epoch = self.track_epoch.wrapping_add(1);
                self.artwork_revision = 0;
                self.artwork_ref = None;
                self.duration_ms = track.duration.map(|d| u64::from(d) * 1000).unwrap_or(0);
            }
            self.position_ms = 0;
            self.state = PlaybackState::Paused;
        } else {
            self.playing_as = None;
            self.variant = MediaVariant::Music;
            self.state = PlaybackState::Idle;
            self.position_ms = 0;
            self.duration_ms = 0;
        }
        self.session_dirty = true;
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn cmd_set_media_variant(
        &mut self,
        variant: MediaVariant,
        alternate_track: Option<Track>,
        offset_ms: i64,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let Some(current) = self.queue.current().cloned() else {
            return Err(RejectReason::EmptyQueue);
        };
        if variant == MediaVariant::Video {
            let valid_video = match &alternate_track {
                Some(alt) => alt.has_video(),
                None => current.has_video(),
            };
            if !valid_video {
                return Err(RejectReason::VariantUnavailable);
            }
        }
        if variant == self.variant && alternate_track == self.playing_as {
            return Ok(());
        }

        let target = alternate_track.as_ref().unwrap_or(&current);
        let target_duration_ms = target.duration.map(|d| u64::from(d) * 1000).unwrap_or(0);
        let now = self.clock.now_monotonic_ms();
        let current_pos = self.effective_position_ms(now);
        let shifted_raw = if offset_ms >= 0 {
            current_pos.saturating_add(offset_ms as u64)
        } else {
            current_pos.saturating_sub(offset_ms.unsigned_abs())
        };
        let shifted_pos = if target_duration_ms > 0 {
            shifted_raw.min(target_duration_ms)
        } else {
            shifted_raw
        };

        let was_active = matches!(
            self.state,
            PlaybackState::Playing | PlaybackState::Buffering
        );
        // Song/Video variants have independent timing: clear any active A-B loop on swap.
        self.ab_loop = None;
        self.ab_last_seek_mono_ms = None;
        self.variant = variant;
        self.playing_as = alternate_track;

        if was_active {
            // Single audio engine: stop previous generation and start new variant cleanly.
            self.start_current_track(shifted_pos, false, events)
        } else {
            // Drop any previously loaded paused stream so the next Play starts the new variant
            // at `shifted_pos` instead of resuming the stale stream.
            self.stop_loaded_audio_and_fence();
            self.pending_seek = None;
            self.position_ms = shifted_pos;
            self.duration_ms = target_duration_ms;
            self.session_dirty = true;
            self.bump_revision();
            events.push(CoreEvent::Playback(self.playback_snapshot()));
            Ok(())
        }
    }

    fn cmd_save_session(&mut self) -> Result<(), RejectReason> {
        self.persist_current_session()
            .map_err(RejectReason::StorageFailed)?;
        Ok(())
    }

    fn cmd_lifecycle(
        &mut self,
        event: AppLifecycleEvent,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        match event {
            AppLifecycleEvent::Foreground | AppLifecycleEvent::UiAttached => {
                self.ui_attached = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            AppLifecycleEvent::Background | AppLifecycleEvent::LockScreen => {
                // Background / lock screen MUST NEVER stop active audio playback.
                Ok(())
            }
            AppLifecycleEvent::UiDetached => {
                // Flutter view detach must not stop audio or drop the playback owner.
                self.ui_attached = false;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            AppLifecycleEvent::AudioInterruptionBegan => {
                if matches!(
                    self.state,
                    PlaybackState::Playing | PlaybackState::Buffering
                ) {
                    self.cmd_pause(false, events)?;
                    self.was_playing_before_interruption = true;
                }
                // If already paused (e.g., nested interruption), preserve existing intent flag.
                Ok(())
            }
            AppLifecycleEvent::AudioInterruptionEnded { should_resume } => {
                let resume = should_resume && self.was_playing_before_interruption;
                self.was_playing_before_interruption = false;
                if resume {
                    return self.cmd_play(events);
                }
                Ok(())
            }
            AppLifecycleEvent::RouteDisconnected => self.cmd_pause(true, events),
            AppLifecycleEvent::AndroidRecentsSwiped => {
                // True task dismissal: halt audio, invalidate generation so stale callbacks
                // cannot auto-resume, emit Playback stop event unconditionally, then persist.
                self.was_playing_before_interruption = false;
                self.queue.fill = None;
                self.pending_radio = None;
                self.sleep_timer = SleepTimer::Off;
                self.ab_loop = None;
                self.ab_last_seek_mono_ms = None;
                self.stop_loaded_audio_and_fence();
                self.pending_seek = None;
                if matches!(
                    self.state,
                    PlaybackState::Playing | PlaybackState::Buffering
                ) {
                    self.state = PlaybackState::Paused;
                }
                #[cfg(feature = "mobile-queue")]
                {
                    self.mobile_closed = true;
                }
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                self.persist_current_session()
                    .map_err(RejectReason::StorageFailed)?;
                Ok(())
            }
        }
    }

    fn cmd_callback(
        &mut self,
        callback: AudioCallback,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        match callback {
            AudioCallback::Started {
                generation,
                duration_ms,
                position_ms,
            } => {
                // Only transition Buffering -> Playing for the active loaded generation.
                if generation != self.generation
                    || self.audio_loaded_generation != Some(generation)
                    || self.state != PlaybackState::Buffering
                {
                    return Ok(());
                }
                self.queue.confirm_playback(generation);
                self.state = PlaybackState::Playing;
                self.position_ms = position_ms;
                if let Some(dur) = duration_ms {
                    self.duration_ms = dur;
                }
                self.last_error = None;
                self.listened_at = self.clock.now_unix_secs();
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            AudioCallback::Position {
                generation,
                position_ms,
                duration_ms,
            } => {
                if generation != self.generation
                    || self.audio_loaded_generation != Some(generation)
                    || !matches!(
                        self.state,
                        PlaybackState::Playing | PlaybackState::Buffering
                    )
                {
                    return Ok(());
                }
                if let Some(dur) = duration_ms {
                    self.duration_ms = dur;
                }
                let now = self.clock.now_monotonic_ms();
                if self.pending_seek_active(now).is_none() && self.position_ms != position_ms {
                    self.position_ms = position_ms;
                    self.session_dirty = true;
                }
                if self.check_sleep_deadline(events)? {
                    return Ok(());
                }
                // Check active A-B loop end boundary with 500ms loop-seek cooldown.
                let cooldown_clear = self
                    .ab_last_seek_mono_ms
                    .is_none_or(|t| now.saturating_sub(t) >= AB_LOOP_COOLDOWN_MS);
                if self.state == PlaybackState::Playing
                    && self.pending_seek_active(now).is_none()
                    && cooldown_clear
                    && let Some((start, end)) = self.active_ab_stretch()
                    && position_ms >= end
                {
                    if self.cmd_seek(start, events).is_ok() {
                        self.ab_last_seek_mono_ms = Some(now);
                        return Ok(());
                    }
                }
                events.push(CoreEvent::Progress {
                    revision: self.revision,
                    generation,
                    position_ms: self.effective_position_ms(now),
                    duration_ms: self.duration_ms,
                    observed_monotonic_ms: now,
                });
                Ok(())
            }
            AudioCallback::SeekFinished {
                generation,
                seek_token,
                position_ms,
            } => {
                if generation != self.generation || self.audio_loaded_generation != Some(generation)
                {
                    return Ok(());
                }
                let Some(pending) = self.pending_seek else {
                    return Ok(());
                };
                if pending.generation != generation || pending.token != seek_token {
                    return Ok(());
                }
                self.pending_seek = None;
                self.position_ms = position_ms;
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            AudioCallback::Ended { generation } => {
                if generation != self.generation
                    || self.audio_loaded_generation != Some(generation)
                    || !matches!(
                        self.state,
                        PlaybackState::Playing | PlaybackState::Buffering
                    )
                {
                    return Ok(());
                }
                // EOF strictly once per generation.
                if self.eof_handled_generation == Some(generation) {
                    return Ok(());
                }
                self.eof_handled_generation = Some(generation);
                self.pending_seek = None;

                let sleep_due = matches!(self.sleep_timer, SleepTimer::EndOfTrack)
                    || matches!(
                        self.sleep_timer,
                        SleepTimer::AtMonotonicMs(d) if self.clock.now_monotonic_ms() >= d
                    );
                if sleep_due {
                    return self.finish_sleep_at_song_end(events);
                }
                if let Some((start, _end)) = self.active_ab_stretch() {
                    self.ab_last_seek_mono_ms = Some(self.clock.now_monotonic_ms());
                    return self.start_current_track(start, false, events);
                }
                if self.queue.repeats_one(&self.hidden) {
                    return self.start_current_track(0, false, events);
                }
                if self.queue.advance_past(&self.hidden) {
                    self.playing_as = None;
                    self.variant = MediaVariant::Music;
                    return self.start_current_track(0, true, events);
                }
                if self.queue.fill.as_ref().is_some_and(|f| f.ran_out) {
                    // Waiting for subsequent playlist pages (`AppendFillPage`) to arrive.
                    self.audio_loaded_generation = None;
                    self.state = PlaybackState::Buffering;
                    self.position_ms = self.duration_ms;
                    self.session_dirty = true;
                    self.bump_revision();
                    events.push(CoreEvent::Playback(self.playback_snapshot()));
                    return Ok(());
                }
                self.audio_loaded_generation = None;
                self.state = PlaybackState::Ended;
                self.position_ms = self.duration_ms;
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            AudioCallback::Failed { generation, error } => {
                if generation != self.generation || self.audio_loaded_generation != Some(generation)
                {
                    return Ok(());
                }
                self.audio_loaded_generation = None;
                self.pending_seek = None;
                self.state = PlaybackState::Error;
                self.last_error = Some(error);
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
            AudioCallback::ArtworkResolved {
                track_epoch,
                artwork_revision,
                artwork_ref,
            } => {
                if self.queue.current().is_none()
                    || track_epoch != self.track_epoch
                    || artwork_revision <= self.artwork_revision
                {
                    return Ok(());
                }
                self.artwork_revision = artwork_revision;
                self.artwork_ref = Some(artwork_ref);
                self.bump_revision();
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                Ok(())
            }
        }
    }

    fn start_current_track(
        &mut self,
        at_ms: u64,
        new_track_epoch: bool,
        events: &mut Vec<CoreEvent>,
    ) -> Result<(), RejectReason> {
        let Some(track) = self.queue.current().cloned() else {
            return Err(RejectReason::EmptyQueue);
        };
        let target_track = self.playing_as.clone().unwrap_or(track);
        let fallback_duration_ms = target_track
            .duration
            .map(|d| u64::from(d) * 1000)
            .unwrap_or(0);

        self.stop_loaded_audio_and_fence();
        let generation = self.generation;
        if new_track_epoch || self.track_epoch == 0 {
            self.track_epoch = self.track_epoch.wrapping_add(1);
            self.artwork_revision = 0;
            self.artwork_ref = None;
            self.ab_loop = None;
            self.ab_last_seek_mono_ms = None;
        }
        self.pending_seek = None;
        self.pending_radio = None;
        self.eof_handled_generation = None;
        self.last_error = None;
        self.was_playing_before_interruption = false;
        #[cfg(feature = "mobile-queue")]
        {
            self.mobile_closed = false;
        }
        self.queue.started();
        self.queue.expect_playback(generation);

        let info = self
            .audio
            .start(generation, &target_track, self.variant, at_ms, self.rate)
            .map_err(|err| {
                self.position_ms = at_ms;
                self.duration_ms = fallback_duration_ms;
                self.state = PlaybackState::Error;
                self.last_error = Some(err);
                self.session_dirty = true;
                self.bump_revision();
                events.push(CoreEvent::Queue(self.queue_snapshot()));
                events.push(CoreEvent::Playback(self.playback_snapshot()));
                RejectReason::AudioFailed(err)
            })?;

        self.audio_loaded_generation = Some(generation);
        self.position_ms = at_ms;
        self.duration_ms = info.duration_ms.unwrap_or(fallback_duration_ms);
        self.state = PlaybackState::Buffering;
        self.session_dirty = true;
        self.bump_revision();
        events.push(CoreEvent::Queue(self.queue_snapshot()));
        events.push(CoreEvent::Playback(self.playback_snapshot()));
        Ok(())
    }

    fn build_session(&self) -> Option<Session> {
        let (queue, index) = self.queue.saved()?;
        let now = self.clock.now_monotonic_ms();
        let position_ms = self.effective_position_ms(now);
        Some(Session {
            queue,
            index,
            position_ms,
            duration_ms: self.duration_ms,
            #[cfg(feature = "mobile-queue")]
            mobile_closed: self.mobile_closed,
            listened_at: if self.state == PlaybackState::Playing {
                self.clock.now_unix_secs()
            } else {
                self.listened_at
            },
            playing_as: self.playing_as.clone(),
            unshuffled: self.queue.saved_order(),
            #[cfg(feature = "mobile-queue")]
            mobile_shuffle_mode: self.queue.mobile_shuffle(),
            #[cfg(feature = "mobile-queue")]
            mobile_shuffle_pins: self.queue.saved_mobile_pins(),
            mixed: self.queue.saved_mixed(),
            queue_radio_rows: self.queue.saved_radio(),
            queue_manual_rows: self.queue.saved_queued(),
            queue_joined_ids: self.queue.saved_joined(),
            list: self.queue_list.clone(),
        })
    }

    fn persist_current_session(&mut self) -> Result<(), crate::storage::StorageError> {
        if !self.session_dirty {
            return Ok(());
        }
        let Some(session) = self.build_session() else {
            return Ok(());
        };
        self.store.save_session(&session)?;
        self.session_dirty = false;
        Ok(())
    }

    fn pending_seek_active(&self, now_ms: u64) -> Option<u64> {
        let p = self.pending_seek?;
        if p.generation == self.generation && now_ms.saturating_sub(p.issued_ms) < SEEK_TIMEOUT_MS {
            Some(p.at_ms)
        } else {
            None
        }
    }

    fn effective_position_ms(&self, now_ms: u64) -> u64 {
        self.pending_seek_active(now_ms).unwrap_or(self.position_ms)
    }

    fn record_cmd_id(&mut self, cmd_id: u64) {
        if self.seen_cmd_ids.len() == MAX_SEEN_CMD_IDS {
            self.seen_cmd_ids.pop_front();
        }
        self.seen_cmd_ids.push_back(cmd_id);
    }

    fn bump_revision(&mut self) {
        self.revision = self.revision.wrapping_add(1);
    }

    fn reject(&self, reason: RejectReason) -> StepOutput {
        StepOutput {
            ack: CommandAck::Rejected {
                reason,
                revision: self.revision,
            },
            events: Vec::new(),
        }
    }
}
