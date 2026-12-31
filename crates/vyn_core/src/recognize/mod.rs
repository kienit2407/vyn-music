//! Music recognition core ported from legacy `src/recognize/` (SongRec 0.8.2,
//! GNU GPL v3).
//!
//! Pure-Rust (`#![forbid(unsafe_code)]`), platform-independent audio
//! fingerprinting (16 kHz mono PCM -> Shazam binary signature), 24-bar FFT
//! live level meter, and Shazam v5 request/response protocol.
//! Zero paid API keys required.

pub mod meter;
pub mod shazam;
pub mod signature;

pub use meter::{BARS, Meter};
pub use shazam::{
    COOL_DOWN_SECS, Heard, SHAZAM_USER_AGENT, ShazamIdentifyRequest, build_identify_request,
    parse_retry_after_secs, parse_shazam_response,
};
pub use signature::{SAMPLE_RATE, Signature};
