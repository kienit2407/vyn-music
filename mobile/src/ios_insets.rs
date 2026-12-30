//! Safe areas for winit's UIApplicationDelegate lifecycle. egui-winit queries
//! connected scenes, which are empty until this app adopts UISceneDelegate.

use objc2::MainThreadMarker;
use objc2_ui_kit::UIApplication;

/// UIKit points and egui points differ when the user changes UI zoom.
pub fn keyboard_top(ctx: &egui::Context) -> Option<f32> {
    let app = UIApplication::sharedApplication(MainThreadMarker::new()?);
    #[allow(deprecated)]
    let window = app.keyWindow().or_else(|| app.windows().firstObject())?;
    let view = window.rootViewController()?.view()?;
    let frame = view.keyboardLayoutGuide().layoutFrame();
    (frame.size.height > view.safeAreaInsets().bottom + 1.0)
        .then(|| ctx.viewport_rect().top() + frame.origin.y as f32 / ctx.zoom_factor())
}

pub fn insets(ctx: &egui::Context) -> Option<egui::SafeAreaInsets> {
    let app = UIApplication::sharedApplication(MainThreadMarker::new()?);
    // This shell has one legacy window, not a scene-based window hierarchy.
    #[allow(deprecated)]
    let window = app.keyWindow().or_else(|| app.windows().firstObject())?;
    let insets = window.rootViewController()?.view()?.safeAreaInsets();
    static LOGGED: std::sync::OnceLock<()> = std::sync::OnceLock::new();
    LOGGED.get_or_init(|| log::info!("iOS safe area: {insets:?}"));
    let zoom = f64::from(ctx.zoom_factor());
    Some(egui::SafeAreaInsets(epaint::MarginF32 {
        top: (insets.top / zoom) as f32,
        right: (insets.right / zoom) as f32,
        bottom: (insets.bottom / zoom) as f32,
        left: (insets.left / zoom) as f32,
    }))
}
