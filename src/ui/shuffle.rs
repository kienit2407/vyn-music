//! Compatibility surface for the canonical core shuffle policy.

pub use vyn_core::shuffle::{shuffle, shuffle_to_play};
#[cfg(any(target_os = "ios", target_os = "android"))]
pub use vyn_core::shuffle::mobile_seed;
