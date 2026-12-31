//! Language-neutral bridge façade over `vyn_core` for Flutter Rust Bridge v2 and host tests.
//!
//! Pure safe Rust (`#![forbid(unsafe_code)]`), zero GUI or network dependencies.
//! Owns a replaceable single-owner playback runtime (no process-global `OnceLock` lock-in),
//! exposes flat FFI-safe DTOs, typed privacy-safe errors, and bounded event subscriptions.
#![forbid(unsafe_code)]

pub mod api;
pub mod dto;
pub mod error;
pub mod runtime;

pub use dto::*;
pub use error::{BridgeError, BridgeErrorCode};
pub use runtime::{BridgeEventStream, BridgeSession, CountingPcmSink, SafeDirectoryWavResolver};
