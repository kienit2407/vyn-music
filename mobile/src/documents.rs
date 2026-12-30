//! The OS owns the external URL. Only temporary copies in our sandbox cross into Rust.
use std::path::{Path, PathBuf};
use std::sync::Mutex;

pub enum Kind {
    Settings,
    Lyrics,
    Picture,
    Audio,
    AudioSingle,
    Export,
}

type Completion = Box<dyn FnOnce(Result<&Path, ()>) + Send>;
struct Request {
    path: PathBuf,
    cleanup: bool,
    completion: Completion,
}

static PENDING: Mutex<Option<Request>> = Mutex::new(None);

pub fn import(kind: Kind, completion: impl FnOnce(Result<&Path, ()>) + Send + 'static) {
    let path = crate::data_dir().join(format!("import-{}", uuid::Uuid::new_v4()));
    start(kind, path, true, Box::new(completion));
}

/// Each selected file gets a numbered directory so duplicate names survive.
/// Only the private temporary directory is removed, even on cancel or failure.
pub fn audio(completion: impl FnOnce(Result<crate::backend::UploadBatch, ()>) + Send + 'static) {
    pick_audio(Kind::Audio, completion);
}

pub fn audio_single(completion: impl FnOnce(Result<crate::backend::UploadBatch, ()>) + Send + 'static) {
    pick_audio(Kind::AudioSingle, completion);
}

fn pick_audio(kind: Kind, completion: impl FnOnce(Result<crate::backend::UploadBatch, ()>) + Send + 'static) {
    let cache = crate::data_dir().join("cache");
    let Ok(copies) = std::fs::create_dir_all(&cache).and_then(|_| tempfile::tempdir_in(cache))
    else {
        completion(Err(()));
        return;
    };
    let path = copies.path().to_owned();
    start(
        kind,
        path,
        false,
        Box::new(move |result| {
            let files = result.and_then(|root| audio_paths(root).map_err(|_| ()));
            completion(files.map(|files| crate::backend::UploadBatch {
                files,
                _copies: Some(copies),
            }));
        }),
    );
}

fn audio_paths(root: &Path) -> std::io::Result<Vec<PathBuf>> {
    let mut files = Vec::new();
    for index in 0..std::fs::read_dir(root)?.count() {
        let mut entries = std::fs::read_dir(root.join(index.to_string()))?;
        let file = entries.next().ok_or(std::io::ErrorKind::InvalidData)??;
        if !file.file_type()?.is_file() || entries.next().is_some() {
            return Err(std::io::ErrorKind::InvalidData.into());
        }
        files.push(file.path());
    }
    if files.is_empty() {
        return Err(std::io::ErrorKind::InvalidData.into());
    }
    Ok(files)
}

pub fn export(path: PathBuf, cleanup: bool, completion: impl FnOnce(bool) + Send + 'static) {
    start(
        Kind::Export,
        path,
        cleanup,
        Box::new(move |r| completion(r.is_ok())),
    );
}

fn start(kind: Kind, path: PathBuf, cleanup: bool, completion: Completion) {
    let kind = match kind {
        Kind::Settings => "settings",
        Kind::Lyrics => "lyrics",
        Kind::Picture => "picture",
        Kind::Audio => "audio",
        Kind::AudioSingle => "audio-single",
        Kind::Export => "export",
    };
    let mut slot = PENDING.lock().unwrap();
    if slot.is_some() {
        drop(slot);
        if cleanup {
            let _ = std::fs::remove_file(path);
        }
        completion(Err(()));
        return;
    }
    *slot = Some(Request {
        path: path.clone(),
        cleanup,
        completion,
    });
    drop(slot);
    if !present(kind, &path) {
        finish(-1);
    }
}

fn finish(status: i32) {
    let Some(job) = PENDING.lock().unwrap().take() else {
        return;
    };
    std::thread::spawn(move || {
        if status != 0 {
            (job.completion)(if status == 1 { Ok(&job.path) } else { Err(()) });
        }
        if job.cleanup {
            let _ = std::fs::remove_file(job.path);
        }
    });
}

#[cfg(target_os = "ios")]
fn present(kind: &str, path: &Path) -> bool {
    use std::ffi::{CString, c_char};
    unsafe extern "C" {
        fn ytm_document(kind: *const c_char, path: *const c_char, done: extern "C" fn(i32));
    }
    extern "C" fn done(status: i32) {
        finish(status);
    }
    let kind = CString::new(kind).unwrap();
    let Ok(path) = CString::new(path.as_os_str().as_encoded_bytes()) else {
        return false;
    };
    unsafe { ytm_document(kind.as_ptr(), path.as_ptr(), done) }
    true
}

#[cfg(target_os = "android")]
fn present(kind: &str, path: &Path) -> bool {
    use jni::objects::JValue;
    crate::android_insets::with_activity(|env, activity| {
        let k = env.new_string(kind)?;
        let p = env.new_string(path.to_string_lossy())?;
        env.call_method(
            activity,
            "document",
            "(Ljava/lang/String;Ljava/lang/String;)V",
            &[JValue::Object(&k), JValue::Object(&p)],
        )?;
        Ok(())
    })
    .is_ok()
}

#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
extern "system" fn Java_dev_ytmrs_mobile_PlayerActivity_documentDone(
    _: jni::JNIEnv,
    _: jni::objects::JClass,
    status: i32,
) {
    finish(status);
}
