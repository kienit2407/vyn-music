//! Dedicated secure storage for paired desktop identity and secret.
//! If unavailable, the caller must keep the pairing session-only (never write plaintext).
const ID_BYTES: usize = 16;
const KEY_BYTES: usize = 32;
const RECORD_BYTES: usize = ID_BYTES + KEY_BYTES;

fn valid_id(id: &str) -> bool {
    id.len() == ID_BYTES && id.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn encode(phone_id: &str, key: &[u8; KEY_BYTES]) -> Option<[u8; RECORD_BYTES]> {
    if !valid_id(phone_id) { return None; }
    let mut record = [0; RECORD_BYTES];
    record[..ID_BYTES].copy_from_slice(phone_id.as_bytes());
    record[ID_BYTES..].copy_from_slice(key);
    Some(record)
}

fn decode(record: &[u8; RECORD_BYTES]) -> Option<([u8; KEY_BYTES], String)> {
    let phone_id = std::str::from_utf8(&record[..ID_BYTES]).ok()?;
    if !valid_id(phone_id) { return None; }
    Some((record[ID_BYTES..].try_into().ok()?, phone_id.to_owned()))
}

#[cfg(any(target_os = "ios", target_os = "android"))]
pub(crate) fn load(desktop_id: &str) -> Option<([u8; KEY_BYTES], String)> {
    if !valid_id(desktop_id) { return None; }
    let mut record = platform::load(desktop_id)?;
    let result = decode(&record);
    record.fill(0);
    result
}

#[cfg(any(target_os = "ios", target_os = "android"))]
pub(crate) fn save(desktop_id: &str, phone_id: &str, key: &[u8; KEY_BYTES]) -> bool {
    if !valid_id(desktop_id) { return false; }
    let Some(mut record) = encode(phone_id, key) else { return false; };
    let result = platform::save(desktop_id, &record);
    record.fill(0);
    result
}

#[cfg(any(target_os = "ios", target_os = "android"))]
pub(crate) fn remove(desktop_id: &str) -> bool {
    valid_id(desktop_id) && platform::remove(desktop_id)
}

#[cfg(target_os = "ios")]
mod platform {
    use super::RECORD_BYTES;
    unsafe extern "C" {
        fn vyn_link_vault_load(peer: *const u8, record: *mut u8) -> i32;
        fn vyn_link_vault_save(peer: *const u8, record: *const u8) -> i32;
        fn vyn_link_vault_remove(peer: *const u8) -> i32;
    }
    pub(super) fn load(peer: &str) -> Option<[u8; RECORD_BYTES]> {
        let mut record = [0; RECORD_BYTES];
        (unsafe { vyn_link_vault_load(peer.as_ptr(), record.as_mut_ptr()) } == 1).then_some(record)
    }
    pub(super) fn save(peer: &str, record: &[u8; RECORD_BYTES]) -> bool {
        unsafe { vyn_link_vault_save(peer.as_ptr(), record.as_ptr()) == 1 }
    }
    pub(super) fn remove(peer: &str) -> bool {
        unsafe { vyn_link_vault_remove(peer.as_ptr()) == 1 }
    }
}

#[cfg(target_os = "android")]
mod platform {
    use super::RECORD_BYTES;
    use jni::objects::{JByteArray, JValue};
    pub(super) fn load(peer: &str) -> Option<[u8; RECORD_BYTES]> {
        let mut result = None;
        crate::android_insets::with_activity(|env, activity| {
            let peer = env.new_string(peer)?;
            let value = env.call_method(activity, "linkVaultLoad", "(Ljava/lang/String;)[B",
                &[JValue::Object(&peer)])?.l()?;
            if !value.is_null() {
                let array = JByteArray::from(value);
                if env.get_array_length(&array)? == RECORD_BYTES as i32 {
                    let mut record = [0; RECORD_BYTES];
                    let mut bytes = [0i8; RECORD_BYTES];
                    env.get_byte_array_region(&array, 0, &mut bytes)?;
                    for (out, byte) in record.iter_mut().zip(bytes.iter()) { *out = *byte as u8; }
                    bytes.fill(0);
                    env.set_byte_array_region(&array, 0, &bytes)?;
                    result = Some(record);
                }
            }
            Ok(())
        }).ok()?;
        result
    }
    pub(super) fn save(peer: &str, record: &[u8; RECORD_BYTES]) -> bool {
        let mut saved = false;
        crate::android_insets::with_activity(|env, activity| {
            let peer = env.new_string(peer)?;
            let bytes = env.byte_array_from_slice(record)?;
            saved = env.call_method(activity, "linkVaultSave", "(Ljava/lang/String;[B)Z",
                &[JValue::Object(&peer), JValue::Object(&bytes)])?.z()?;
            Ok(())
        }).is_ok() && saved
    }
    pub(super) fn remove(peer: &str) -> bool {
        let mut removed = false;
        crate::android_insets::with_activity(|env, activity| {
            let peer = env.new_string(peer)?;
            removed = env.call_method(activity, "linkVaultRemove", "(Ljava/lang/String;)Z",
                &[JValue::Object(&peer)])?.z()?;
            Ok(())
        }).is_ok() && removed
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fixed_record_roundtrip_and_id_validation() {
        let key = [0x9f; KEY_BYTES];
        let phone = "0123456789abcdef";
        let record = encode(phone, &key).unwrap();
        assert_eq!(decode(&record), Some((key, phone.to_owned())));
        for bad in ["0123456789abcdef0", "", "0123456789ABCDEF", "0123456789abcde/", "é123456789abcd"] {
            assert!(encode(bad, &key).is_none());
        }
    }
    #[test]
    fn malformed_record_rejected() {
        let mut record = [0xff; RECORD_BYTES];
        assert!(decode(&record).is_none());
        record[..ID_BYTES].copy_from_slice(b"0123456789abcdef");
        assert!(decode(&record).is_some());
        record[0] = b'/';
        assert!(decode(&record).is_none());
    }
}
