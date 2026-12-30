//! Android's media session forwards the same events as the other OS players.
use jni::objects::JValue;
use souvlaki::{
    MediaControlEvent as Event, MediaMetadata, MediaPlayback, MediaPosition, PlatformConfig,
};
use std::sync::Mutex;

type Handler = Box<dyn Fn(Event) -> bool + Send>;
static HANDLER: Mutex<Option<Handler>> = Mutex::new(None);

#[derive(Default)]
pub struct MediaControls {
    title: String,
    artist: String,
    duration: i64,
}

impl MediaControls {
    pub fn new(_: PlatformConfig<'_>) -> jni::errors::Result<Self> {
        Ok(Self::default())
    }

    pub fn attach(
        &mut self,
        callback: impl Fn(Event) -> bool + Send + 'static,
    ) -> jni::errors::Result<()> {
        *HANDLER.lock().unwrap() = Some(Box::new(callback));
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
            env.call_method(
                activity,
                "playback",
                "(Ljava/lang/String;Ljava/lang/String;JJI)V",
                &[
                    JValue::Object(&title),
                    JValue::Object(&artist),
                    JValue::Long(self.duration),
                    JValue::Long(position),
                    JValue::Int(state),
                ],
            )?;
            Ok(())
        });
        if let Err(e) = &result {
            log::warn!("media session unavailable: {e}");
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
