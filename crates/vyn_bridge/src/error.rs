//! Typed, privacy-safe bridge errors (never expose raw filesystem paths, credentials, or tokens).

use std::fmt;

use serde::{Deserialize, Serialize};
use vyn_core::playback::{PlaybackError, RejectReason};
use vyn_core::playlist_io::PlaylistIoError;
use vyn_core::sound_profile::SoundStoreError;
use vyn_core::storage::StorageError;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum BridgeErrorCode {
    NotInitialized,
    AlreadyInitialized,
    SessionClosed,
    InvalidArgument,
    CommandRejected,
    StorageError,
    PlaybackError,
    SoundProfileError,
    PlaylistIoError,
    InternalError,
}

/// Human-safe, FFI-translatable error returned across the Flutter/Rust boundary.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct BridgeError {
    pub code: BridgeErrorCode,
    pub recoverable: bool,
    pub detail: String,
}

impl BridgeError {
    pub fn new(code: BridgeErrorCode, recoverable: bool, detail: impl Into<String>) -> Self {
        Self {
            code,
            recoverable,
            detail: detail.into(),
        }
    }

    pub fn not_initialized() -> Self {
        Self::new(
            BridgeErrorCode::NotInitialized,
            true,
            "bridge session is not initialized",
        )
    }

    pub fn already_initialized() -> Self {
        Self::new(
            BridgeErrorCode::AlreadyInitialized,
            false,
            "bridge session is already active with a different data directory",
        )
    }

    pub fn invalid_argument(detail: impl Into<String>) -> Self {
        Self::new(BridgeErrorCode::InvalidArgument, false, detail)
    }
}

impl fmt::Display for BridgeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{:?}: {}", self.code, self.detail)
    }
}

impl std::error::Error for BridgeError {}

impl From<StorageError> for BridgeError {
    fn from(err: StorageError) -> Self {
        let recoverable = matches!(
            err,
            StorageError::WriterUnavailable | StorageError::RecoveryRequired
        );
        Self::new(
            BridgeErrorCode::StorageError,
            recoverable,
            format!("storage failure: {err:?}"),
        )
    }
}

impl From<PlaybackError> for BridgeError {
    fn from(err: PlaybackError) -> Self {
        match err {
            PlaybackError::OwnerClosed => Self::new(
                BridgeErrorCode::SessionClosed,
                true,
                "playback owner closed",
            ),
            PlaybackError::QueueFull => Self::new(
                BridgeErrorCode::PlaybackError,
                true,
                "command queue saturated; retry",
            ),
            PlaybackError::Storage(s) => Self::from(s),
            other => Self::new(
                BridgeErrorCode::PlaybackError,
                false,
                format!("playback failure: {other:?}"),
            ),
        }
    }
}

impl From<RejectReason> for BridgeError {
    fn from(reason: RejectReason) -> Self {
        let recoverable = matches!(
            reason,
            RejectReason::StaleRevision { .. } | RejectReason::NotInitialized
        );
        Self::new(
            BridgeErrorCode::CommandRejected,
            recoverable,
            format!("command rejected: {reason:?}"),
        )
    }
}

impl From<SoundStoreError> for BridgeError {
    fn from(err: SoundStoreError) -> Self {
        let recoverable = matches!(err, SoundStoreError::Io(_));
        Self::new(
            BridgeErrorCode::SoundProfileError,
            recoverable,
            err.to_string(),
        )
    }
}

impl From<PlaylistIoError> for BridgeError {
    fn from(err: PlaylistIoError) -> Self {
        Self::new(BridgeErrorCode::PlaylistIoError, false, err.to_string())
    }
}
