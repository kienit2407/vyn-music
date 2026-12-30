//! Android's explicit system installer handoff; download verification is core-owned.
use std::path::Path;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum InstallOutcome {
    InstallerOpened,
    PermissionRequired,
}

/// The Java bridge validates the same SHA again, the app ID, release signing
/// certificate, expected versionName and greater versionCode. This does not
/// silently install anything, and does not claim the user accepted the prompt.
pub fn handoff(path: &Path, sha256: &str, version: &str) -> Result<InstallOutcome, String> {
    use jni::objects::{JString, JValue};
    let path = path
        .to_str()
        .ok_or_else(|| "invalid update path".to_owned())?;
    let mut status = String::new();
    crate::android_insets::with_activity(|env, activity| {
        let path = env.new_string(path)?;
        let sha = env.new_string(sha256)?;
        let version = env.new_string(version)?;
        let value = env
            .call_method(
                activity,
                "vynInstallVerifiedUpdate",
                "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
                &[
                    JValue::Object(&path),
                    JValue::Object(&sha),
                    JValue::Object(&version),
                ],
            )?
            .l()?;
        if !value.is_null() {
            status = env.get_string(&JString::from(value))?.into();
        }
        Ok(())
    })
    .map_err(|_| "Android installer unavailable".to_owned())?;
    match status.as_str() {
        "installer_opened" => Ok(InstallOutcome::InstallerOpened),
        "permission_required" => Ok(InstallOutcome::PermissionRequired),
        "error:signer" => {
            Err("APK signing certificate or package does not match this Vyn release".to_owned())
        }
        "error:version" => Err("APK version is not the expected newer Vyn release".to_owned()),
        "error:digest" => Err("APK integrity check failed".to_owned()),
        _ => Err("Android could not verify or open the update installer".to_owned()),
    }
}
