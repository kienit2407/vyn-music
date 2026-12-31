//! Single-owner actor thread, bounded command queue, starvation-free subscriber backpressure,
//! panic-safe closed signaling, and idempotent joined shutdown.

use std::collections::VecDeque;
use std::sync::{
    Arc, Condvar, Mutex,
    atomic::{AtomicBool, Ordering},
    mpsc::{self, SyncSender, TrySendError},
};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use super::engine::PlaybackEngine;
use super::types::{
    AudioCallback, AudioOutput, Clock, Command, CommandAck, CommandEnvelope, CommandSource,
    CoreEvent, PlaybackError, PlaybackSnapshot, QueueSnapshot, SessionPersistence,
};

const DEFAULT_COMMAND_QUEUE_BOUND: usize = 128;
const DEFAULT_SUBSCRIBER_BOUND: usize = 64;

enum ActorMsg {
    Command {
        envelope: CommandEnvelope,
        reply: mpsc::SyncSender<CommandAck>,
    },
    /// Non-blocking audio/media callback posted from worker threads without waiting for an ack,
    /// structurally preventing AB-BA deadlocks with `AudioOutput::shutdown()`.
    Callback(AudioCallback),
    Subscribe {
        capacity: usize,
        reply: mpsc::SyncSender<EventSubscription>,
    },
    Snapshot {
        reply: mpsc::SyncSender<(PlaybackSnapshot, QueueSnapshot)>,
    },
    Shutdown {
        reply: mpsc::SyncSender<Result<(), PlaybackError>>,
    },
}

struct SubInner {
    capacity: usize,
    queue: VecDeque<CoreEvent>,
    /// When durable events overflow `capacity`, record the latest missed revision so
    /// `EventSubscription::recv()` ALWAYS delivers `ResyncRequired` once space drains,
    /// even if the stream goes completely quiet afterward.
    pending_resync_revision: Option<u64>,
    closed: bool,
    receiver_dropped: bool,
}

struct SubscriberSlot {
    state: Arc<(Mutex<SubInner>, Condvar)>,
}

impl SubscriberSlot {
    fn new(capacity: usize) -> (Self, EventSubscription) {
        let state = Arc::new((
            Mutex::new(SubInner {
                capacity: capacity.max(2),
                queue: VecDeque::with_capacity(capacity.max(2)),
                pending_resync_revision: None,
                closed: false,
                receiver_dropped: false,
            }),
            Condvar::new(),
        ));
        (
            Self {
                state: Arc::clone(&state),
            },
            EventSubscription { state },
        )
    }

    /// Push a batch of events from a single engine step without blocking the owner thread.
    /// Returns `false` if the receiver was dropped and this slot should be removed.
    fn push_step(&self, events: &[CoreEvent]) -> bool {
        let (lock, cv) = &*self.state;
        let mut inner = lock.lock().unwrap_or_else(|e| e.into_inner());
        if inner.receiver_dropped {
            return false;
        }
        // Check if the entire durable batch fits; avoid tearing a multi-event step across resync.
        let durable_count = events
            .iter()
            .filter(|e| !matches!(e, CoreEvent::Progress { .. }))
            .count();
        if inner.pending_resync_revision.is_some()
            || (durable_count > 0 && inner.queue.len() + durable_count > inner.capacity)
        {
            if let Some(rev) = events.last().map(event_revision) {
                inner.pending_resync_revision = Some(
                    inner
                        .pending_resync_revision
                        .map_or(rev, |prev| prev.max(rev)),
                );
            }
            cv.notify_one();
            return true;
        }
        for event in events {
            if matches!(event, CoreEvent::Progress { .. }) && inner.queue.len() >= inner.capacity {
                // Coalesce transient progress tick when full.
                continue;
            }
            inner.queue.push_back(event.clone());
        }
        cv.notify_one();
        true
    }

    fn close(&self) {
        let (lock, cv) = &*self.state;
        let mut inner = lock.lock().unwrap_or_else(|e| e.into_inner());
        inner.closed = true;
        cv.notify_all();
    }
}

impl Drop for SubscriberSlot {
    fn drop(&mut self) {
        // Ensure blocked EventSubscription::recv() always wakes even if the actor unwinds.
        self.close();
    }
}

/// Bounded event stream returned by `PlaybackHandle::subscribe()`.
/// Delivers canonical initial snapshots, coalesces transient progress ticks under pressure,
/// and guarantees starvation-free `CoreEvent::ResyncRequired` delivery after durable overflow.
pub struct EventSubscription {
    state: Arc<(Mutex<SubInner>, Condvar)>,
}

impl EventSubscription {
    pub fn recv(&self) -> Option<CoreEvent> {
        let (lock, cv) = &*self.state;
        let mut inner = lock.lock().unwrap_or_else(|e| e.into_inner());
        loop {
            if let Some(ev) = Self::pop_next(&mut inner) {
                return Some(ev);
            }
            if inner.closed {
                return None;
            }
            inner = cv.wait(inner).unwrap_or_else(|e| e.into_inner());
        }
    }

    pub fn try_recv(&self) -> Option<CoreEvent> {
        let (lock, _) = &*self.state;
        let mut inner = lock.lock().unwrap_or_else(|e| e.into_inner());
        Self::pop_next(&mut inner)
    }

    pub fn recv_timeout(&self, timeout: Duration) -> Option<CoreEvent> {
        let deadline = Instant::now() + timeout;
        let (lock, cv) = &*self.state;
        let mut inner = lock.lock().unwrap_or_else(|e| e.into_inner());
        loop {
            if let Some(ev) = Self::pop_next(&mut inner) {
                return Some(ev);
            }
            if inner.closed {
                return None;
            }
            let Some(remaining) = deadline.checked_duration_since(Instant::now()) else {
                return None;
            };
            let (next, res) = cv
                .wait_timeout(inner, remaining)
                .unwrap_or_else(|e| e.into_inner());
            inner = next;
            if res.timed_out() {
                return Self::pop_next(&mut inner);
            }
        }
    }

    fn pop_next(inner: &mut SubInner) -> Option<CoreEvent> {
        if let Some(ev) = inner.queue.pop_front() {
            return Some(ev);
        }
        inner
            .pending_resync_revision
            .take()
            .map(|revision| CoreEvent::ResyncRequired { revision })
    }
}

impl Drop for EventSubscription {
    fn drop(&mut self) {
        let (lock, _) = &*self.state;
        let mut inner = lock.lock().unwrap_or_else(|e| e.into_inner());
        inner.receiver_dropped = true;
    }
}

struct CloseOnDrop(Arc<AtomicBool>);
impl Drop for CloseOnDrop {
    fn drop(&mut self) {
        self.0.store(true, Ordering::Release);
    }
}

/// Thread-safe handle shared by UI, MediaSession, Control Center, and platform adapters.
/// Dropping a handle never shuts down the owner; call `shutdown()` explicitly on true app exit.
#[derive(Clone)]
pub struct PlaybackHandle {
    tx: SyncSender<ActorMsg>,
    closed: Arc<AtomicBool>,
}

/// Owning runtime handle that joins the single playback owner thread on `shutdown()` or `Drop`.
pub struct PlaybackActor {
    handle: PlaybackHandle,
    join: Mutex<Option<JoinHandle<()>>>,
}

impl PlaybackActor {
    pub fn spawn<C, A, S>(clock: C, audio: A, store: S) -> Self
    where
        C: Clock,
        A: AudioOutput,
        S: SessionPersistence,
    {
        Self::try_spawn_with_bounds(clock, audio, store, DEFAULT_COMMAND_QUEUE_BOUND)
            .expect("spawn playback owner thread")
    }

    pub fn try_spawn<C, A, S>(clock: C, audio: A, store: S) -> Result<Self, PlaybackError>
    where
        C: Clock,
        A: AudioOutput,
        S: SessionPersistence,
    {
        Self::try_spawn_with_bounds(clock, audio, store, DEFAULT_COMMAND_QUEUE_BOUND)
    }

    pub fn try_spawn_with_bounds<C, A, S>(
        clock: C,
        audio: A,
        store: S,
        command_bound: usize,
    ) -> Result<Self, PlaybackError>
    where
        C: Clock,
        A: AudioOutput,
        S: SessionPersistence,
    {
        let bound = command_bound.max(1);
        let (tx, rx) = mpsc::sync_channel::<ActorMsg>(bound);
        let closed = Arc::new(AtomicBool::new(false));
        let closed_worker = Arc::clone(&closed);

        let join = thread::Builder::new()
            .name("vyn-playback-owner".into())
            .spawn(move || {
                let _close_guard = CloseOnDrop(closed_worker);
                let mut engine = PlaybackEngine::new(clock, audio, store);
                let mut subscribers: Vec<SubscriberSlot> = Vec::new();
                while let Ok(msg) = rx.recv() {
                    match msg {
                        ActorMsg::Command { envelope, reply } => {
                            let step = engine.handle(envelope);
                            let _ = reply.send(step.ack);
                            fanout(&mut subscribers, &step.events);
                        }
                        ActorMsg::Callback(callback) => {
                            let envelope = CommandEnvelope::new(0, Command::Callback(callback))
                                .with_source(CommandSource::System);
                            let step = engine.handle(envelope);
                            fanout(&mut subscribers, &step.events);
                        }
                        ActorMsg::Subscribe { capacity, reply } => {
                            let (slot, sub) = SubscriberSlot::new(capacity);
                            let initial = [
                                CoreEvent::Playback(engine.playback_snapshot()),
                                CoreEvent::Queue(engine.queue_snapshot()),
                            ];
                            if slot.push_step(&initial) {
                                subscribers.push(slot);
                            }
                            let _ = reply.send(sub);
                        }
                        ActorMsg::Snapshot { reply } => {
                            let _ =
                                reply.send((engine.playback_snapshot(), engine.queue_snapshot()));
                        }
                        ActorMsg::Shutdown { reply } => {
                            let (events, res) = engine.shutdown();
                            fanout(&mut subscribers, &events);
                            for sub in subscribers.drain(..) {
                                sub.close();
                            }
                            let _ = reply.send(res);
                            break;
                        }
                    }
                }
                for sub in subscribers.drain(..) {
                    sub.close();
                }
            })
            .map_err(|_| PlaybackError::SpawnFailed)?;

        Ok(Self {
            handle: PlaybackHandle { tx, closed },
            join: Mutex::new(Some(join)),
        })
    }

    pub fn handle(&self) -> PlaybackHandle {
        self.handle.clone()
    }

    /// Idempotent shutdown: persists final state, stops audio, notifies & closes streams,
    /// and joins the single owner thread.
    pub fn shutdown(&self) -> Result<(), PlaybackError> {
        let mut res = Ok(());
        if !self.handle.closed.load(Ordering::Acquire) {
            let (reply_tx, reply_rx) = mpsc::sync_channel(1);
            if self
                .handle
                .tx
                .send(ActorMsg::Shutdown { reply: reply_tx })
                .is_ok()
            {
                res = reply_rx.recv().unwrap_or(Ok(()));
            }
        }
        if let Ok(mut slot) = self.join.lock()
            && let Some(join) = slot.take()
        {
            let _ = join.join();
        }
        res
    }
}

impl Drop for PlaybackActor {
    fn drop(&mut self) {
        let _ = self.shutdown();
    }
}

impl PlaybackHandle {
    pub fn is_closed(&self) -> bool {
        self.closed.load(Ordering::Acquire)
    }

    /// Send a command to the single owner and wait for its synchronous ack.
    /// Uses bounded backpressure (`try_send`) so callers cannot hang indefinitely on overload.
    /// Always returns `Err(PlaybackError::OwnerClosed)` once the owner is closed.
    pub fn send(&self, envelope: CommandEnvelope) -> Result<CommandAck, PlaybackError> {
        if self.is_closed() {
            return Err(PlaybackError::OwnerClosed);
        }
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        match self.tx.try_send(ActorMsg::Command {
            envelope,
            reply: reply_tx,
        }) {
            Ok(()) => reply_rx.recv().map_err(|_| PlaybackError::OwnerClosed),
            Err(TrySendError::Full(_)) => Err(PlaybackError::QueueFull),
            Err(TrySendError::Disconnected(_)) => Err(PlaybackError::OwnerClosed),
        }
    }

    /// Post an asynchronous audio/media callback without blocking for a synchronous ack.
    /// Audio worker threads MUST use this instead of `send()` to prevent AB-BA deadlocks
    /// when `PlaybackActor::shutdown()` joins the audio worker.
    pub fn post_callback(&self, callback: AudioCallback) -> Result<(), PlaybackError> {
        if self.is_closed() {
            return Err(PlaybackError::OwnerClosed);
        }
        self.tx
            .try_send(ActorMsg::Callback(callback))
            .map_err(|e| match e {
                TrySendError::Full(_) => PlaybackError::QueueFull,
                TrySendError::Disconnected(_) => PlaybackError::OwnerClosed,
            })
    }

    /// Subscribe to canonical snapshots + events with default bounded capacity.
    pub fn subscribe(&self) -> Result<EventSubscription, PlaybackError> {
        self.subscribe_with_capacity(DEFAULT_SUBSCRIBER_BOUND)
    }

    /// Subscribe with explicit bounded queue capacity (useful for backpressure testing).
    pub fn subscribe_with_capacity(
        &self,
        capacity: usize,
    ) -> Result<EventSubscription, PlaybackError> {
        if self.is_closed() {
            return Err(PlaybackError::OwnerClosed);
        }
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        self.tx
            .try_send(ActorMsg::Subscribe {
                capacity,
                reply: reply_tx,
            })
            .map_err(|e| match e {
                TrySendError::Full(_) => PlaybackError::QueueFull,
                TrySendError::Disconnected(_) => PlaybackError::OwnerClosed,
            })?;
        reply_rx.recv().map_err(|_| PlaybackError::OwnerClosed)
    }

    /// Fetch the latest authoritative playback and queue snapshots (e.g. after `ResyncRequired`).
    pub fn snapshots(&self) -> Result<(PlaybackSnapshot, QueueSnapshot), PlaybackError> {
        if self.is_closed() {
            return Err(PlaybackError::OwnerClosed);
        }
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        self.tx
            .try_send(ActorMsg::Snapshot { reply: reply_tx })
            .map_err(|e| match e {
                TrySendError::Full(_) => PlaybackError::QueueFull,
                TrySendError::Disconnected(_) => PlaybackError::OwnerClosed,
            })?;
        reply_rx.recv().map_err(|_| PlaybackError::OwnerClosed)
    }
}

fn fanout(subscribers: &mut Vec<SubscriberSlot>, events: &[CoreEvent]) {
    if events.is_empty() || subscribers.is_empty() {
        return;
    }
    subscribers.retain(|sub| sub.push_step(events));
}

fn event_revision(event: &CoreEvent) -> u64 {
    match event {
        CoreEvent::Playback(s) => s.revision,
        CoreEvent::Queue(s) => s.revision,
        CoreEvent::Progress { revision, .. }
        | CoreEvent::ResyncRequired { revision }
        | CoreEvent::ShutdownComplete { revision } => *revision,
    }
}
