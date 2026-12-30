//! Reads Android system-bar and display-cutout insets through JNI, because
//! winit's Android backend does not fill `RawInput::safe_area_insets`.

use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use jni::objects::{JObject, JString, JValue};
use jni::JavaVM;

type AndroidApp = winit::platform::android::activity::AndroidApp;

static APP: OnceLock<AndroidApp> = OnceLock::new();
static DATA_DIR: OnceLock<std::path::PathBuf> = OnceLock::new();
/// Left, top, right, bottom, in native pixels.
type Edges = [i32; 4];
static CACHE: Mutex<Option<(Instant, Edges)>> = Mutex::new(None);

pub fn set_app(app: AndroidApp) {
    let dir = query_data_dir(&app).expect("Android application data directory unavailable");
    let _ = DATA_DIR.set(dir);
    let _ = APP.set(app);
}

/// Keep the sandbox path available to workers that aren't attached to the JVM.
pub fn data_dir() -> std::path::PathBuf {
    DATA_DIR.get().expect("Android activity not initialized").clone()
}

fn query_data_dir(app: &AndroidApp) -> Result<std::path::PathBuf, jni::errors::Error> {
    let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr().cast())? };
    let mut env = vm.attach_current_thread()?;
    let activity = unsafe { JObject::from_raw(app.activity_as_ptr().cast()) };
    env.with_local_frame(8, |env| {
        let info = env
            .call_method(&activity, "getApplicationInfo", "()Landroid/content/pm/ApplicationInfo;", &[])?
            .l()?;
        let path = env.get_field(&info, "dataDir", "Ljava/lang/String;")?.l()?;
        let path: String = env.get_string(&JString::from(path))?.into();
        Ok(std::path::PathBuf::from(path))
    })
}

/// Window insets in egui points, including lateral bars/cutouts in landscape.
pub fn insets(ctx: &egui::Context) -> egui::SafeAreaInsets {
    let now = Instant::now();
    let cached = CACHE.lock().ok().and_then(|cache| *cache);
    let pixels = if let Some((at, pixels)) = cached
        && now.duration_since(at) < Duration::from_millis(180)
    {
        pixels
    } else {
        let pixels = APP.get().and_then(|app| query(app).ok())
            .or_else(|| cached.map(|(_, pixels)| pixels))
            .unwrap_or_default();
        if let Ok(mut cache) = CACHE.lock() {
            *cache = Some((now, pixels));
        }
        pixels
    };
    let scale = ctx.pixels_per_point().max(1.0);
    let [left, top, right, bottom] = pixels.map(|v| v.max(0) as f32 / scale);
    egui::SafeAreaInsets(epaint::MarginF32 { left, top, right, bottom })
}

/// Use the visible display frame rather than subtracting the IME inset from a
/// surface Android may have resized already. Express its bottom in view coordinates.
pub fn keyboard_top(ctx: &egui::Context) -> Option<f32> {
    static VISIBLE: Mutex<Option<(Instant, Option<i32>)>> = Mutex::new(None);
    let now = Instant::now();
    let cached = VISIBLE.lock().ok().and_then(|v| *v);
    let bottom = if let Some((at, value)) = cached
        && now.duration_since(at) < Duration::from_millis(100)
    {
        value
    } else {
        let mut px = None;
        let _ = with_activity(|env, activity| {
            let window = env.call_method(activity, "getWindow", "()Landroid/view/Window;", &[])?.l()?;
            let view = env.call_method(&window, "getDecorView", "()Landroid/view/View;", &[])?.l()?;
            let frame = env.new_object("android/graphics/Rect", "()V", &[])?;
            env.call_method(&view, "getWindowVisibleDisplayFrame", "(Landroid/graphics/Rect;)V", &[JValue::Object(&frame)])?;
            let origin = env.new_int_array(2)?;
            env.call_method(&view, "getLocationOnScreen", "([I)V", &[JValue::Object(origin.as_ref())])?;
            let mut xy = [0; 2];
            env.get_int_array_region(&origin, 0, &mut xy)?;
            let y = env.get_field(&frame, "bottom", "I")?.i()? - xy[1];
            px = (y > 0).then_some(y);
            Ok(())
        });
        if let Ok(mut cache) = VISIBLE.lock() {
            *cache = Some((now, px));
        }
        px
    }?;
    Some(ctx.viewport_rect().top() + bottom as f32 / ctx.pixels_per_point())
}

fn query(app: &AndroidApp) -> Result<Edges, jni::errors::Error> {
    let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr().cast())? };
    let mut env = vm.attach_current_thread()?;
    let sdk = app.config().sdk_version();
    let activity = unsafe { JObject::from_raw(app.activity_as_ptr().cast()) };
    env.with_local_frame(8, |env| {
        let window = env
            .call_method(&activity, "getWindow", "()Landroid/view/Window;", &[])?
            .l()?;
        let decor = env
            .call_method(&window, "getDecorView", "()Landroid/view/View;", &[])?
            .l()?;
        let insets = env
            .call_method(
                &decor,
                "getRootWindowInsets",
                "()Landroid/view/WindowInsets;",
                &[],
            )?
            .l()?;
        if insets.as_raw().is_null() {
            return Ok([0; 4]);
        }
        if sdk >= 30 {
            let ty = env.find_class("android/view/WindowInsets$Type")?;
            let bars = env.call_static_method(&ty, "systemBars", "()I", &[])?.i()?;
            let cutout = env.call_static_method(&ty, "displayCutout", "()I", &[])?.i()?;
            let values = env
                .call_method(
                    &insets,
                    "getInsets",
                    "(I)Landroid/graphics/Insets;",
                    &[JValue::Int(bars | cutout)],
                )?
                .l()?;
            Ok([
                env.get_field(&values, "left", "I")?.i()?,
                env.get_field(&values, "top", "I")?.i()?,
                env.get_field(&values, "right", "I")?.i()?,
                env.get_field(&values, "bottom", "I")?.i()?,
            ])
        } else {
            let mut edges = [0; 4];
            for (edge, method) in edges.iter_mut().zip([
                "getSystemWindowInsetLeft", "getSystemWindowInsetTop",
                "getSystemWindowInsetRight", "getSystemWindowInsetBottom",
            ]) {
                *edge = env.call_method(&insets, method, "()I", &[])?.i()?;
            }
            // API 28–29: a cutout may overlap a bar, so take max rather than add.
            if sdk >= 28 {
                let cutout = env.call_method(
                    &insets, "getDisplayCutout", "()Landroid/view/DisplayCutout;", &[],
                )?.l()?;
                if !cutout.is_null() {
                    for (edge, method) in edges.iter_mut().zip([
                        "getSafeInsetLeft", "getSafeInsetTop",
                        "getSafeInsetRight", "getSafeInsetBottom",
                    ]) {
                        *edge = (*edge).max(env.call_method(&cutout, method, "()I", &[])?.i()?);
                    }
                }
            }
            Ok(edges)
        }
    })
}

pub fn with_activity(f: impl FnOnce(&mut jni::JNIEnv, &JObject) -> jni::errors::Result<()>) -> jni::errors::Result<()> {
    let app = APP.get().ok_or(jni::errors::Error::NullPtr("activity"))?;
    let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr().cast())? };
    let mut env = vm.attach_current_thread()?;
    let activity = unsafe { JObject::from_raw(app.activity_as_ptr().cast()) };
    let result = env.with_local_frame(12, |env| f(env, &activity));
    if result.is_err() && env.exception_check()? {
        env.exception_clear()?;
    }
    result
}
