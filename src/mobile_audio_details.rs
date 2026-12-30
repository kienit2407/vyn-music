//! Audio details for the playing buffer. Full-track RMS follows Aeri's seek waveform.

use std::sync::Arc;

use lofty::config::ParseOptions;
use lofty::file::{AudioFile, FileType};
use lofty::mp4::{Mp4Codec, Mp4File};
use lofty::probe::Probe;
use rodio::Source;

use crate::stream::{self, Shared, StreamReader};

const MAX_DURATION_MS: u64 = 20 * 60 * 1_000;
const MAX_WAVEFORM_BYTES: u64 = 40 * 1024 * 1024;
const MOMENTS: usize = 480;

#[derive(Default)]
pub struct Analysis {
    pub quality: Option<Quality>,
    pub waveform: Option<Waveform>,
}

struct Codec {
    name: &'static str,
    lossless: bool,
}

impl Codec {
    const fn lossy(name: &'static str) -> Self {
        Self {
            name,
            lossless: false,
        }
    }

    const fn lossless(name: &'static str) -> Self {
        Self {
            name,
            lossless: true,
        }
    }
}

pub struct Quality {
    codec: Codec,
    kbps: Option<u32>,
    bits: Option<u8>,
    sample_rate: u32,
}

impl Quality {
    pub fn label(&self, full: bool) -> String {
        let mut parts = vec![self.codec.name.to_owned()];
        if self.codec.lossless {
            if let Some(bits) = self.bits {
                parts.push(crate::tr!("mobile-audio-bits", bits = i64::from(bits)));
            }
        } else if let Some(kbps) = self.kbps {
            parts.push(crate::tr!("mobile-audio-kbps", kbps = i64::from(kbps)));
        }
        if full || self.codec.lossless {
            let khz = f64::from(self.sample_rate) / 1000.0;
            parts.push(crate::tr!("mobile-audio-khz", khz = khz));
        }
        parts.join(" · ")
    }
}

pub struct Waveform {
    moments: Vec<f32>,
    duration: f32,
}

impl Waveform {
    pub fn fits(&self, duration: f32) -> bool {
        (self.duration - duration).abs() <= 3.0
    }

    pub fn bars(&self, count: usize) -> impl Iterator<Item = f32> + '_ {
        spread(&self.moments, count)
    }
}

fn spread(values: &[f32], count: usize) -> impl Iterator<Item = f32> + '_ {
    let len = values.len();
    let count = if len == 0 { 0 } else { count };
    (0..count).map(move |i| {
        let start = i * len / count;
        let end = ((i + 1) * len / count).max(start + 1);
        values[start..end].iter().sum::<f32>() / (end - start) as f32
    })
}

/// The audio codec must come from the file or playback parser, not the suffix.
fn codec(shared: &Arc<Shared>) -> Option<(Codec, Option<u32>, Option<u8>, u64)> {
    if shared.opus {
        // Opening this playback decoder already verified the Opus track.
        return Some((Codec::lossy("Opus"), None, None, 0));
    }
    if shared.segments.is_some() {
        // Our HLS decoder specifically opens an AAC audio track.
        return Some((Codec::lossy("AAC"), None, None, 0));
    }
    let options = ParseOptions::new().read_tags(false).read_cover_art(false);
    let probe = Probe::new(StreamReader::new(shared.clone()))
        .options(options)
        .guess_file_type()
        .ok()?;
    if probe.file_type()? == FileType::Mp4 {
        let file = Mp4File::read_from(&mut probe.into_inner(), options).ok()?;
        let p = file.properties();
        let codec = match p.codec()? {
            Mp4Codec::AAC => Codec::lossy("AAC"),
            Mp4Codec::ALAC => Codec::lossless("ALAC"),
            Mp4Codec::MP3 => Codec::lossy("MP3"),
            Mp4Codec::FLAC => Codec::lossless("FLAC"),
            _ => return None,
        };
        return Some((
            codec,
            p.audio_bitrate(),
            p.bit_depth(),
            p.duration().as_millis() as u64,
        ));
    }
    let codec = match probe.file_type()? {
        FileType::Mpeg => Codec::lossy("MP3"),
        FileType::Aac => Codec::lossy("AAC"),
        FileType::Opus => Codec::lossy("Opus"),
        FileType::Vorbis => Codec::lossy("Vorbis"),
        FileType::Flac => Codec::lossless("FLAC"),
        _ => return None,
    };
    let file = probe.read().ok()?;
    let p = file.properties();
    Some((
        codec,
        p.audio_bitrate(),
        p.bit_depth(),
        p.duration().as_millis() as u64,
    ))
}

fn average_kbps(bytes: u64, duration_ms: u64) -> Option<u32> {
    if bytes == 0 || duration_ms == 0 {
        return None;
    }
    let rounded = (u128::from(bytes) * 8 + u128::from(duration_ms) / 2) / u128::from(duration_ms);
    u32::try_from(rounded).ok().filter(|&n| n > 0)
}

fn waveform(song: &mut impl Source, valid: &impl Fn() -> bool) -> Option<Waveform> {
    let rate = song.sample_rate();
    let channels = song.channels();
    let samples_per_second = rate.get() as usize * channels.get() as usize;
    let window = samples_per_second / 20;
    let longest = samples_per_second * (MAX_DURATION_MS / 1000) as usize;
    let mut rms = Vec::new();
    let mut samples = 0;
    while valid() {
        if song.sample_rate() != rate || song.channels() != channels {
            return None;
        }
        let (mut power, mut count) = (0.0, 0);
        for sample in song.by_ref().take(window.max(1)) {
            if sample.is_finite() {
                power += sample * sample;
            }
            count += 1;
        }
        if count == 0 {
            let mut moments: Vec<_> = spread(&rms, rms.len().min(MOMENTS)).collect();
            let peak = moments.iter().copied().fold(0.0, f32::max);
            if peak <= 1e-4 {
                return None;
            }
            moments.iter_mut().for_each(|m| *m = (*m / peak).powf(1.5));
            return Some(Waveform {
                moments,
                duration: samples as f32 / samples_per_second as f32,
            });
        }
        samples += count;
        if samples > longest {
            return None;
        }
        rms.push((power / count as f32).sqrt());
    }
    None
}

/// Parse and decode only an immutable snapshot of an already complete buffer.
pub fn analyze(shared: &Shared, show_waveform: bool, valid: impl Fn() -> bool) -> Option<Analysis> {
    let snapshot = shared.complete_snapshot()?;
    let mut song = stream::decoder(snapshot.clone(), true).ok()?;
    let quality = codec(&snapshot).map(|(codec, kbps, bits, duration_ms)| Quality {
        codec,
        kbps: kbps.filter(|&n| n > 0).or_else(|| {
            let duration_ms = if duration_ms == 0 {
                shared.duration_ms
            } else {
                duration_ms
            };
            average_kbps(shared.total, duration_ms)
        }),
        bits: bits.filter(|&n| n > 0),
        sample_rate: song.sample_rate().get(),
    });
    let waveform = if show_waveform
        && shared.duration_ms <= MAX_DURATION_MS
        && shared.total <= MAX_WAVEFORM_BYTES
    {
        waveform(&mut song, &valid)
    } else {
        None
    };
    valid().then_some(Analysis { quality, waveform })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn waveform_preserves_the_position_of_the_loud_section() {
        let rate = 8_000u32;
        let samples = (0..rate * 4)
            .map(|i| {
                let magnitude = if (rate..2 * rate).contains(&i) {
                    0.8
                } else {
                    0.2
                };
                if i % 2 == 0 { magnitude } else { -magnitude }
            })
            .collect::<Vec<_>>();
        let mut source = rodio::buffer::SamplesBuffer::new(
            std::num::NonZero::new(1).unwrap(),
            std::num::NonZero::new(rate).unwrap(),
            samples,
        );
        let wave = waveform(&mut source, &|| true).unwrap();
        let bars: Vec<_> = wave.bars(4).collect();
        assert_eq!(wave.duration, 4.0);
        assert!(bars[1] > 0.99);
        for i in [0, 2, 3] {
            assert!((0.12..0.13).contains(&bars[i]));
        }
    }

    #[test]
    fn bitrate_requires_measured_length_and_size() {
        assert_eq!(average_kbps(320_000, 20_000), Some(128));
        assert_eq!(average_kbps(320_000, 0), None);
        assert_eq!(average_kbps(0, 20_000), None);
        assert_eq!(average_kbps(u64::MAX, 1), None);
    }
}
