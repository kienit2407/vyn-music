//! Android's media session forwards the same events as the other OS players.
use jni::objects::{JObject,JValue};
use souvlaki::{
    MediaControlEvent as Event, MediaMetadata, MediaPlayback, MediaPosition, PlatformConfig,
};
use std::sync::{Arc,Mutex};
use std::sync::atomic::{AtomicBool,AtomicI64,Ordering};
use std::sync::mpsc::{self,Receiver,TryRecvError};
use std::time::{Duration,Instant};

type Handler = Box<dyn Fn(Event) -> bool + Send>;
static HANDLER: Mutex<Option<Handler>> = Mutex::new(None);
// The task owns the engine even while OS media controls are disabled. Fence
// callbacks and pause directly on definitive close, without needing a frame.
static TASK_CLOSING: AtomicBool = AtomicBool::new(false);
static TASK_AUDIO: Mutex<Option<crate::audio::AudioHandle>> = Mutex::new(None);

pub fn task_closing() -> bool {
    TASK_CLOSING.load(Ordering::Acquire)
}

fn pause_closing_audio(audio: &crate::audio::AudioHandle) {
    audio.status.wanted_gen.store(u64::MAX, Ordering::Release);
    audio.send(crate::audio::AudioCmd::Pause);
}

pub fn register_task_audio(audio: crate::audio::AudioHandle) {
    if let Ok(mut slot) = TASK_AUDIO.lock() {
        if task_closing() {
            pause_closing_audio(&audio);
        }
        *slot = Some(audio);
    }
}

#[unsafe(no_mangle)]
extern "system" fn Java_dev_ytmrs_mobile_PlayerActivity_closeNativeTask(
    _: jni::JNIEnv,
    _: jni::objects::JClass,
) {
    TASK_CLOSING.store(true, Ordering::Release);
    if let Ok(mut handler) = HANDLER.lock() {
        handler.take();
    }
    if let Ok(slot) = TASK_AUDIO.lock()
        && let Some(audio) = slot.as_ref()
    {
        // Fence any in-flight decoder; Pause retains current position for
        // eframe's final save.
        pause_closing_audio(audio);
    }
}

pub fn finish_task_audio() {
    if TASK_CLOSING.load(Ordering::Acquire)
        && let Ok(mut slot) = TASK_AUDIO.lock()
        && let Some(audio) = slot.take()
    {
        audio.send(crate::audio::AudioCmd::Stop);
    }
}
// Monotonic across disable/re-enable of the media controls in this process.
static ART_REVISION: AtomicI64=AtomicI64::new(1);
fn next_art_revision()->i64 {ART_REVISION.fetch_add(1,Ordering::Relaxed)}
static LOCAL_COVER_BUSY:AtomicBool=AtomicBool::new(false);
struct LocalCoverGuard;
impl Drop for LocalCoverGuard {
    fn drop(&mut self){LOCAL_COVER_BUSY.store(false,Ordering::Release);}
}
type LocalCoverResult=(String,i64,Option<Arc<[u8]>>);
fn same_art_request(current:&str,revision:i64,id:&str,asked:i64)->bool {
    current==id && revision==asked
}
#[cfg(test)]
#[test]
fn local_cover_race_and_clear(){
    assert!(same_art_request("a",1,"a",1));
    assert!(!same_art_request("b",2,"a",1));
    assert!(!same_art_request("a",3,"a",1));
    assert!(!same_art_request("",4,"a",1));
}

#[derive(Default)]
pub struct MediaControls {
    title: String,
    artist: String,
    duration: i64,
    art_track: String,
    art_keys: Vec<String>,
    art: Option<Arc<[u8]>>,
    art_revision: i64,
    sent_revision: Option<i64>,
    last_disk_probe: Option<Instant>,
    local_attempted: bool,
    local_cover: Option<Receiver<LocalCoverResult>>,
}

impl MediaControls {
    pub fn new(_: PlatformConfig<'_>) -> jni::errors::Result<Self> {
        Ok(Self::default())
    }

    pub fn attach(
        &mut self,
        callback: impl Fn(Event) -> bool + Send + 'static,
    ) -> jni::errors::Result<()> {
        let mut handler = HANDLER.lock().unwrap();
        if !TASK_CLOSING.load(Ordering::Acquire) {
            *handler = Some(Box::new(callback));
        }
        Ok(())
    }

    pub fn detach(&mut self) -> jni::errors::Result<()> {
        HANDLER.lock().unwrap().take();
        Ok(())
    }

    pub fn set_metadata(&mut self, metadata: MediaMetadata<'_>) -> jni::errors::Result<()> {
        self.title = metadata.title.unwrap_or_default().to_owned();
        self.artist = metadata.artist.unwrap_or_default().to_owned();
        self.duration = metadata.duration.map_or(-1, |d| d.as_millis() as i64);
        Ok(())
    }

    pub fn set_artwork_keys(&mut self, id:&str, thumbs:&[crate::model::Thumb]) {
        if self.art_track!=id {
            self.art_track=id.to_owned();
            self.art_keys.clear();
            self.art=None;
            self.art_revision=next_art_revision();
            self.last_disk_probe=None;
            self.local_attempted=false;
            // Keep the one old job until it completes; exact request fence below.
        }
        // Existing local tagged art or precisely identified public thumbnail
        // keys already fetched by the UI. No URI is opened or requested here.
        let local=format!("{}{}",crate::images::FILE_COVER,id);
        if self.art_keys.is_empty(){self.art_keys.push(local);}
        for thumb in thumbs.iter().take(8) {
            if !crate::images::android_public_thumb_url(&thumb.url) {continue;}
            for key in std::iter::once(thumb.url.clone())
                .chain([180,240,360,544,720,960,1200,120,60,2*crate::art::SIZE].into_iter().map(|px|crate::model::sized(&thumb.url,px))) {
                if self.art_keys.len()<89 && !self.art_keys.contains(&key){self.art_keys.push(key);}
            }
        }
        // The existing accent worker may choose a thumbnail beyond the first
        // eight. Keep its exact request URL as a single additional known key.
        if let Some(url) = crate::model::pick(thumbs, 120) {
            let key = crate::model::sized(&crate::model::sized(url, 544), 2*crate::art::SIZE);
            if crate::images::android_public_thumb_url(&key) && !self.art_keys.contains(&key) {
                // Repeated same-track metadata changes must not grow the key set.
                if self.art_keys.len() >= 90 { self.art_keys.pop(); }
                self.art_keys.push(key);
            }
        }
    }

    // Reuse the existing background/accent image request. Its revision and exact
    // known thumbnail must still be current; don't replace higher-res cached art.
    pub fn artwork_request(&self, id: &str) -> Option<i64> {
        (self.art.is_none() && !id.is_empty() && self.art_track == id).then_some(self.art_revision)
    }

    pub fn accept_fetched_art(&mut self, id: &str, asked: i64, url: &str, bytes: Arc<[u8]>) -> bool {
        if self.art.is_some() || !same_art_request(&self.art_track, self.art_revision, id, asked)
            || id.is_empty() || !crate::images::android_public_thumb_url(url)
            || !self.art_keys.iter().any(|key| key == url)
            || bytes.is_empty() || bytes.len() > crate::images::MEDIA_ART_MAX
        { return false; }
        self.art = Some(bytes);
        self.art_revision = next_art_revision();
        true
    }

    pub fn refresh_artwork(&mut self,wake:Arc<dyn Fn()+Send+Sync>)->bool {
        let local_result=self.local_cover.as_ref().map(Receiver::try_recv);
        match local_result {
            Some(Ok((id,asked,art)))=>{
                self.local_cover=None;
                if self.art.is_none() && same_art_request(&self.art_track,self.art_revision,&id,asked)
                    && let Some(art)=art {
                    self.art=Some(art);
                    self.art_revision=next_art_revision();
                    return true;
                }
            }
            Some(Err(TryRecvError::Disconnected))=>self.local_cover=None,
            _=>{}
        }
        if self.art.is_some()||self.art_keys.is_empty(){return false;}
        let disk=self.last_disk_probe.is_none_or(|at|at.elapsed()>=Duration::from_millis(500));
        if disk {self.last_disk_probe=Some(Instant::now());}
        if let Some(art)=crate::images::android_cached_art(&self.art_keys,disk) {
            self.art=Some(art);
            self.art_revision=next_art_revision();
            return true;
        }
        // The uploaded GPU texture may have discarded the original local bytes.
        // One process-wide worker reads only the current authorized import.
        if !self.local_attempted && self.local_cover.is_none()
            && self.art_track.starts_with(crate::downloads::local_import::PREFIX)
            && LOCAL_COVER_BUSY.compare_exchange(false,true,Ordering::AcqRel,Ordering::Relaxed).is_ok()
        {
            self.local_attempted=true;
            let id=self.art_track.clone();
            let asked=self.art_revision;
            let (tx,rx)=mpsc::sync_channel(1);
            let result=std::thread::Builder::new().name("vyn-local-cover".into()).spawn(move||{
                let guard=LocalCoverGuard;
                let art=crate::downloads::android_imported_cover(&id).map(Arc::<[u8]>::from);
                drop(guard);
                let _=tx.send((id,asked,art));
                wake();
            });
            if result.is_ok(){self.local_cover=Some(rx);}
            else{LOCAL_COVER_BUSY.store(false,Ordering::Release);}
        }
        false
    }

    pub fn set_playback(&mut self, playback: MediaPlayback) -> jni::errors::Result<()> {
        let (state, at) = match playback {
            MediaPlayback::Playing { progress } => (1, progress),
            MediaPlayback::Paused { progress } => (0, progress),
            MediaPlayback::Stopped => (-1, None),
        };
        let position = at.map_or(0, |p| p.0.as_millis() as i64);
        let result = crate::android_insets::with_activity(|env, activity| {
            let title = env.new_string(&self.title)?;
            let artist = env.new_string(&self.artist)?;
            // Direct JNI byte array, not an Intent/Binder payload. Only hand
            // bytes across when the artwork revision actually changes.
            let art = if self.sent_revision!=Some(self.art_revision) {
                if let Some(bytes)=&self.art {JObject::from(env.byte_array_from_slice(bytes)?)}
                else {JObject::null()}
            } else {JObject::null()};
            env.call_method(
                activity,
                "playback",
                "(Ljava/lang/String;Ljava/lang/String;JJIJ[B)V",
                &[
                    JValue::Object(&title),
                    JValue::Object(&artist),
                    JValue::Long(self.duration),
                    JValue::Long(position),
                    JValue::Int(state),
                    JValue::Long(self.art_revision),
                    JValue::Object(&art),
                ],
            )?;
            Ok(())
        });
        if let Err(e) = &result {
            log::warn!("media session unavailable: {e}");
        } else if state<0 {
            self.sent_revision=None;
            self.art_track.clear();
            self.art_keys.clear();
            self.local_attempted=false;
            self.art=None;
            self.art_revision=next_art_revision();
        } else {
            self.sent_revision=Some(self.art_revision);
        }
        result
    }
}

#[unsafe(no_mangle)]
extern "system" fn Java_dev_ytmrs_mobile_PlaybackService_control(
    _: jni::JNIEnv,
    _: jni::objects::JClass,
    action: i32,
    at: i64,
) -> jni::sys::jboolean {
    if TASK_CLOSING.load(Ordering::Acquire) {
        return 0;
    }
    let event = match action {
        1 => Event::Play,
        2 => Event::Pause,
        3 => Event::Next,
        4 => Event::Previous,
        5 if at >= 0 => {
            Event::SetPosition(MediaPosition(std::time::Duration::from_millis(at as u64)))
        }
        _ => return 0,
    };
    HANDLER
        .lock()
        .ok()
        .is_some_and(|slot| slot.as_ref().is_some_and(|handler| handler(event)))
        .into()
}
