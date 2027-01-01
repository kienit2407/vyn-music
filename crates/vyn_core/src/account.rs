//! Device-local Google account session via cookie sign-in (Aeri-style).
//!
//! Mirrors the desktop `src/login.rs` flow: harvest a `Cookie` header from a
//! Google sign-in, keep the `SAPISID`-family cookies that authenticate
//! YouTube Music requests, and persist them inside the app-private data dir.
//! Raw cookies never leave the data dir and never appear in UI preferences.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

/// File name of the persisted account session inside the bridge data dir.
pub const ACCOUNT_FILE_NAME: &str = "account.json";

/// Persisted, secret-free view of the signed-in Google session.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountSession {
    pub signed_in: bool,
    /// Full `Cookie` request header stored for authenticated requests.
    pub cookie_header: String,
    pub display_name: Option<String>,
    pub handle: Option<String>,
    /// Stable account id derived from the session cookies (never the raw cookie).
    pub account_id: String,
}

/// Privacy-safe errors: never contain cookie values or file paths.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AccountError {
    EmptyCookie,
    MissingSapisid,
    Io(io::ErrorKind),
}

impl std::fmt::Display for AccountError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::EmptyCookie => write!(f, "cookie sign-in rejected: empty cookie header"),
            Self::MissingSapisid => {
                write!(f, "cookie sign-in rejected: missing SAPISID cookie")
            }
            Self::Io(kind) => write!(f, "account storage {kind:?}"),
        }
    }
}

impl std::error::Error for AccountError {}

/// Parses a raw `Cookie` request header into unique name/value pairs.
pub fn parse_cookie_header(header: &str) -> Result<BTreeMap<String, String>, AccountError> {
    if header.trim().is_empty() {
        return Err(AccountError::EmptyCookie);
    }
    let mut map = BTreeMap::new();
    for part in header.split(';') {
        let Some((name, value)) = part.split_once('=') else {
            continue;
        };
        let name = name.trim();
        if name.is_empty() {
            continue;
        }
        map.insert(name.to_owned(), value.trim().to_owned());
    }
    if map.is_empty() {
        return Err(AccountError::EmptyCookie);
    }
    Ok(map)
}

fn fnv1a64(bytes: &[u8]) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for b in bytes {
        hash ^= u64::from(*b);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    hash
}

/// Builds the stored session from a pasted/harvested Cookie header.
/// Requires a non-empty `SAPISID` (or `__Secure-1PAPISID`) fallback, and keeps
/// the full `youtube.com` cookie header (all non-empty pairs) so authenticated
/// YouTube Music InnerTube requests receive every required domain cookie.
pub fn session_from_cookie(header: &str) -> Result<AccountSession, AccountError> {
    let pairs = parse_cookie_header(header)?;
    let sapisid = pairs
        .get("SAPISID")
        .or_else(|| pairs.get("__Secure-1PAPISID"))
        .map(String::as_str)
        .ok_or(AccountError::MissingSapisid)?;
    if sapisid.trim().is_empty() {
        return Err(AccountError::MissingSapisid);
    }
    let kept: Vec<String> = pairs
        .iter()
        .filter(|(_, value)| !value.trim().is_empty())
        .map(|(name, value)| format!("{name}={value}"))
        .collect();
    Ok(AccountSession {
        signed_in: true,
        cookie_header: kept.join("; "),
        display_name: None,
        handle: None,
        account_id: format!("sapisid-{:016x}", fnv1a64(sapisid.as_bytes())),
    })
}

pub fn session_path(data_dir: &Path) -> PathBuf {
    data_dir.join(ACCOUNT_FILE_NAME)
}

/// Loads the persisted session, or `None` when signed out / never signed in.
pub fn load(data_dir: &Path) -> Result<Option<AccountSession>, AccountError> {
    match fs::read(session_path(data_dir)) {
        Ok(bytes) => serde_json::from_slice(&bytes)
            .map(Some)
            .map_err(|_| AccountError::Io(io::ErrorKind::InvalidData)),
        Err(err) if err.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(err) => Err(AccountError::Io(err.kind())),
    }
}

pub fn save(data_dir: &Path, session: &AccountSession) -> Result<(), AccountError> {
    let bytes =
        serde_json::to_vec(session).map_err(|_| AccountError::Io(io::ErrorKind::InvalidData))?;
    fs::write(session_path(data_dir), bytes).map_err(|e| AccountError::Io(e.kind()))
}

/// Idempotently removes the persisted session.
pub fn clear(data_dir: &Path) -> Result<(), AccountError> {
    match fs::remove_file(session_path(data_dir)) {
        Ok(()) => Ok(()),
        Err(err) if err.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(err) => Err(AccountError::Io(err.kind())),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "vyn-account-test-{}-{}",
            tag,
            uuid::Uuid::new_v4().simple()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn parses_cookie_header_with_unique_pairs() {
        let map = parse_cookie_header("SAPISID=abc; SSID=xyz; SAPISID=dup").unwrap();
        assert_eq!(map.get("SAPISID").unwrap(), "dup");
        assert_eq!(map.len(), 2);
    }

    #[test]
    fn rejects_empty_and_malformed_headers() {
        assert_eq!(parse_cookie_header(""), Err(AccountError::EmptyCookie));
        assert_eq!(parse_cookie_header(";;;"), Err(AccountError::EmptyCookie));
    }

    #[test]
    fn requires_sapisid_or_secure_fallback() {
        assert_eq!(
            session_from_cookie("SSID=xyz; other=1"),
            Err(AccountError::MissingSapisid)
        );
        let session = session_from_cookie("__Secure-1PAPISID=fallback; SAPISID=x").unwrap();
        assert!(session.signed_in);
        assert!(session.account_id.starts_with("sapisid-"));
    }

    #[test]
    fn keeps_all_non_empty_domain_cookies_in_header() {
        let session = session_from_cookie(
            "SAPISID=s1; SSID=i1; __Secure-1PSID=t1; HSID=h1; LOGIN_INFO=li1; EMPTY=",
        )
        .unwrap();
        assert!(session.cookie_header.contains("SAPISID=s1"));
        assert!(session.cookie_header.contains("HSID=h1"));
        assert!(session.cookie_header.contains("LOGIN_INFO=li1"));
        assert!(!session.cookie_header.contains("EMPTY="));
    }

    #[test]
    fn save_load_clear_roundtrip() {
        let dir = temp_dir("roundtrip");
        assert_eq!(load(&dir).unwrap(), None);
        let session = session_from_cookie("SAPISID=s1; SSID=i1").unwrap();
        save(&dir, &session).unwrap();
        assert_eq!(load(&dir).unwrap(), Some(session));
        clear(&dir).unwrap();
        clear(&dir).unwrap(); // idempotent
        assert_eq!(load(&dir).unwrap(), None);
        fs::remove_dir_all(&dir).unwrap();
    }
}