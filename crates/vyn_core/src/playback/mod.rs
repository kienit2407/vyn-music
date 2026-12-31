//! Headless single-owner playback engine and actor runtime.
//!
//! All transport, queue, media-variant, lifecycle, and session persistence mutations
//! serialize through one owner without depending on egui, Flutter, or network clients.

pub mod ab_loop;
pub mod actor;
pub mod engine;
pub mod radio;
pub mod types;

pub use ab_loop::{AB_LOOP_COOLDOWN_MS, AB_MIN_LEN_MS, AbLoop, loop_latest_ms};
pub use actor::{EventSubscription, PlaybackActor, PlaybackHandle};
pub use engine::{PlaybackEngine, StepOutput};
pub use radio::{RadioNotice, RadioQueueDecision};
pub use types::{
    AppLifecycleEvent, AudioCallback, AudioOutput, AudioStartInfo, Clock, Command, CommandAck,
    CommandEnvelope, CommandSource, CoreEvent, MediaVariant, OwnerLifecycle, PlaybackError,
    PlaybackSnapshot, PlaybackState, QueueItemView, QueueSnapshot, RejectReason,
    SessionPersistence, SleepTimer, SystemClock,
};

use crate::session::Session;
use crate::storage::{AtomicStore, CommitOutcome, StorageError};

impl SessionPersistence for AtomicStore {
    fn load_session(&self) -> Result<Option<Session>, StorageError> {
        self.document().session()
    }

    fn save_session(&mut self, session: &Session) -> Result<CommitOutcome, StorageError> {
        self.save_session(session)
    }
}
