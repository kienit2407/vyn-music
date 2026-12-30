//! What the computer is playing, as it plays: mono samples off the default output.
//! Windows: WASAPI loopback, which cpal opens for an output device's input. macOS 14.6
//! on: a Core Audio tap, likewise through cpal. Linux: the default output's monitor, from
//! `parec`.

// The ordering isn't read on the platforms without a capture.
#[allow(unused_imports)]
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use super::Problem;

pub enum Event {
    /// The samples' rate, and how many channels the device had before they were folded to
    /// mono, before any.
    Rate(u32, usize),
    Audio(Vec<f32>),
    Failed(Problem),
}

pub type Tx = tokio::sync::mpsc::UnboundedSender<Event>;

/// Records until `stop`. Blocks: run it on a thread of its own.
pub fn record(stop: &AtomicBool, tx: &Tx) {
    if let Err(p) = run(stop, tx) {
        let _ = tx.send(Event::Failed(p));
    }
}

/// How often it looks at `stop`.
const TICK: Duration = Duration::from_millis(50);

// CPAL iOS reports our own asynchronous AVAudioSession route configuration
// as StreamInvalidated. A startup stream may be rebuilt once, but only
// before any nonempty input has been delivered to the recognizer.
#[cfg(any(target_os = "ios", test))]
struct IosCaptureStart {
    state: std::sync::atomic::AtomicU8,
    may_retry: bool,
    accepting: AtomicBool,
}
#[cfg(any(target_os = "ios", test))]
impl IosCaptureStart {
    const OPEN:u8=0;
    const DELIVERED:u8=1;
    const RETRY:u8=2;
    const FAILED:u8=3;
    fn new(may_retry:bool)->Self {
        Self{state:std::sync::atomic::AtomicU8::new(Self::OPEN),may_retry,accepting:AtomicBool::new(false)}
    }
    fn enable_audio(&self){self.accepting.store(true,Ordering::Release);}
    fn accept_audio(&self,nonempty:bool)->bool {
        if !nonempty || !self.accepting.load(Ordering::Acquire){return false;}
        matches!(self.state.compare_exchange(Self::OPEN,Self::DELIVERED,Ordering::AcqRel,Ordering::Acquire),
            Ok(_)|Err(Self::DELIVERED))
    }
    fn route_error(&self,invalidated:bool,message:Option<&str>)->bool {
        self.may_retry && invalidated && message==Some("Audio route changed")
            && self.state.compare_exchange(Self::OPEN,Self::RETRY,Ordering::AcqRel,Ordering::Acquire).is_ok()
    }
    fn retry_requested(&self)->bool {self.state.load(Ordering::Acquire)==Self::RETRY}
    fn failed(&self)->bool {self.state.load(Ordering::Acquire)==Self::FAILED}
    fn fail(&self)->bool {
        // Only the first terminal error owns the stream; an earlier fatal
        // error cannot turn into a retry, nor can abandoned callbacks win.
        let mut current=self.state.load(Ordering::Acquire);
        loop {
            if matches!(current,Self::RETRY|Self::FAILED){return false;}
            match self.state.compare_exchange(current,Self::FAILED,Ordering::AcqRel,Ordering::Acquire){
                Ok(_)=>return true,Err(next)=>current=next,
            }
        }
    }
}
#[cfg(target_os = "ios")]
fn session_problem(e:crate::microphone::SessionError)->Problem {
    match e {
        crate::microphone::SessionError::Route=>Problem::NoDevice,
        crate::microphone::SessionError::Permission=>Problem::PermissionDenied,
        crate::microphone::SessionError::Setup=>Problem::Unsupported,
        crate::microphone::SessionError::Unsettled=>Problem::DeviceChanged,
    }
}
#[cfg(target_os = "ios")]
fn ios_capture_problem(kind:cpal::ErrorKind,fallback:Problem)->Problem {
    match kind {
        cpal::ErrorKind::PermissionDenied=>Problem::PermissionDenied,
        cpal::ErrorKind::DeviceNotAvailable=>Problem::NoDevice,
        cpal::ErrorKind::DeviceChanged | cpal::ErrorKind::StreamInvalidated=>Problem::DeviceChanged,
        _=>fallback,
    }
}
#[cfg(any(target_os = "ios",test))]
fn wait_route_settle(stop:&AtomicBool,delay:Duration)->bool {
    let began=std::time::Instant::now();
    loop {
        if stop.load(Ordering::Acquire){return false;}
        let left=delay.saturating_sub(began.elapsed());
        if left.is_zero(){return true;}
        std::thread::sleep(left.min(Duration::from_millis(20)));
    }
}

#[cfg(any(windows, target_os = "android", target_os = "ios", target_os = "macos"))]
fn run(stop: &AtomicBool, tx: &Tx) -> Result<(), Problem> {
    #[cfg(target_os = "ios")]
    {
        if stop.load(Ordering::Acquire){return Ok(());}
        let Some(session)=crate::microphone::Session::begin(stop).map_err(session_problem)? else{return Ok(());};
        if !session.wait_ready(stop).map_err(session_problem)? {return Ok(());}
        let startup=std::sync::Arc::new(IosCaptureStart::new(true));
        run_stream(stop,tx,startup.clone())?;
        // run_stream has dropped the invalidated unit, rejecting its old callbacks.
        // Retain the same session transaction: no permission request or playback restart.
        if startup.retry_requested() {
            if !session.wait_ready(stop).map_err(|e|{
                log::warn!("recognize: capture stage=route-rebuild-check kind={e:?}");
                session_problem(e)
            })? {return Ok(());}
            if stop.load(Ordering::Acquire){return Ok(());}
            log::warn!("recognize: capture stage=route-rebuild attempt=1");
            run_stream(stop,tx,std::sync::Arc::new(IosCaptureStart::new(false)))?;
        }
        return Ok(());
    }
    #[cfg(not(target_os = "ios"))]
    run_stream(stop,tx)
}

#[cfg(any(windows, target_os = "android", target_os = "ios", target_os = "macos"))]
fn run_stream(stop: &AtomicBool, tx: &Tx,
    #[cfg(target_os = "ios")] startup:std::sync::Arc<IosCaptureStart>,
) -> Result<(), Problem> {
    use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
    use cpal::{FromSample, SampleFormat, SizedSample};
    if stop.load(Ordering::Acquire){return Ok(());}
    #[cfg(any(target_os = "android", target_os = "ios"))]
    let device = cpal::default_host()
        .default_input_device()
        .ok_or(Problem::NoDevice)?;
    #[cfg(any(windows, target_os = "macos"))]
    let device = cpal::default_host()
        .default_output_device()
        .ok_or(Problem::NoDevice)?;
    // cpal taps an output only when it has no input of its own (a headset's would be its
    // microphone), and its loopback needs macOS 14.6 (CoreAudio's tap, from 14.2, is linked
    // weakly for before).
    #[cfg(target_os = "macos")]
    if !macos_at_least(14, 6) {
        return Err(Problem::Unsupported);
    }
    #[cfg(target_os = "macos")]
    if device.supports_input() {
        return Err(Problem::HeadsetOutput);
    }
    #[cfg(any(target_os = "android", target_os = "ios"))]
    let config = device
        .default_input_config()
        .map_err(|e| {
            #[cfg(target_os = "ios")]
            let problem=ios_capture_problem(e.kind(),Problem::NoDevice);
            #[cfg(not(target_os = "ios"))]
            let problem=Problem::NoDevice;
            failed(e,problem)
        })?;
    #[cfg(any(windows, target_os = "macos"))]
    let config = device
        .default_output_config()
        .map_err(|e| failed(e, Problem::NoDevice))?;
    // Canceled while the device took its time to answer.
    if stop.load(Ordering::Relaxed) {
        return Ok(());
    }
    let channels = config.channels() as usize;
    log::info!(
        "recognize: capturing {} Hz, {channels} channels, {}",
        config.sample_rate(),
        config.sample_format()
    );
    let _ = tx.send(Event::Rate(config.sample_rate(), channels));

    fn build<T: SizedSample>(
        device: &cpal::Device,
        config: cpal::StreamConfig,
        channels: usize,
        tx: &Tx,
        #[cfg(target_os = "ios")] startup:std::sync::Arc<IosCaptureStart>,
    ) -> Result<cpal::Stream, cpal::Error>
    where
        f32: FromSample<T>,
    {
        let (tx, lost) = (tx.clone(), tx.clone());
        #[cfg(target_os = "ios")]
        let starts_audio=startup.clone();
        let audio = move |data: &[T], _: &_| {
            #[cfg(target_os = "ios")]
            if !starts_audio.accept_audio(!data.is_empty()){return;}
            let _ = tx.send(Event::Audio(mono(data, channels)));
        };
        // The device went away or changed format: this recording is over. Not a glitch, nor
        // the stream following a new default output.
        let err = move |e: cpal::Error| {
            use cpal::ErrorKind::{DeviceChanged, RealtimeDenied, Xrun};
            #[cfg(target_os = "ios")]
            {
                if startup.retry_requested(){return;}
                if startup.route_error(e.kind()==cpal::ErrorKind::StreamInvalidated,e.message()) {
                    log::warn!("recognize: capture stage=route-start kind=StreamInvalidated retry=true");
                    return;
                }
                if startup.retry_requested(){return;}
            }
            #[cfg(target_os = "ios")]
            if !matches!(e.kind(), Xrun | RealtimeDenied) {
                if !startup.fail(){return;}
                log::warn!("recognize: capture stage=input-callback kind={:?} route_change={}",e.kind(),e.message()==Some("Audio route changed"));
                let _=lost.send(Event::Failed(ios_capture_problem(e.kind(),Problem::DeviceChanged)));
            }
            #[cfg(not(target_os = "ios"))]
            if !matches!(e.kind(), Xrun | RealtimeDenied | DeviceChanged) {
                log::warn!("recognize: capture: {e}");
                let _=lost.send(Event::Failed(Problem::DeviceChanged));
            }
        };
        device.build_input_stream(config, audio, err, None)
    }
    let c = config.config();
    let stream = match config.sample_format() {
        SampleFormat::F32 => build::<f32>(&device, c, channels, tx, #[cfg(target_os = "ios")] startup.clone()),
        SampleFormat::I16 => build::<i16>(&device, c, channels, tx, #[cfg(target_os = "ios")] startup.clone()),
        SampleFormat::I32 => build::<i32>(&device, c, channels, tx, #[cfg(target_os = "ios")] startup.clone()),
        f => {
            log::warn!("recognize: can't record {f}");
            return Err(Problem::Unsupported);
        }
    }
    // No permission to record what plays, on macOS.
    .map_err(|e| {
        #[cfg(target_os = "ios")]
        let problem=ios_capture_problem(e.kind(),Problem::Unsupported);
        #[cfg(not(target_os = "ios"))]
        let problem=Problem::Unsupported;
        failed(e,problem)
    })?;
    #[cfg(target_os = "ios")]
    if startup.retry_requested() || stop.load(Ordering::Acquire){return Ok(());}
    if let Err(e)=stream.play(){
        #[cfg(target_os = "ios")]
        if startup.retry_requested(){return Ok(());}
        #[cfg(target_os = "ios")]
        let problem=ios_capture_problem(e.kind(),Problem::Unsupported);
        #[cfg(not(target_os = "ios"))]
        let problem=Problem::Unsupported;
        return Err(failed(e,problem));
    }
    #[cfg(target_os = "ios")]
    {
        // Hold only the startup buffers for a bounded AudioUnit warm-up. A
        // category notification arriving just after the first buffer can still
        // trigger one safe rebuild; once data is delivered, never retry.
        if !wait_route_settle(stop,Duration::from_millis(120)) || startup.retry_requested() || startup.failed() {return Ok(());}
        startup.enable_audio();
    }
    while !stop.load(Ordering::Relaxed) {
        #[cfg(target_os = "ios")]
        if startup.retry_requested() || startup.failed(){break;}
        std::thread::sleep(TICK);
    }
    Ok(())
}

/// The macOS version is `major.minor` or later.
#[cfg(target_os = "macos")]
fn macos_at_least(major: u32, minor: u32) -> bool {
    let out = std::process::Command::new("sw_vers")
        .arg("-productVersion")
        .output()
        .ok();
    let v = out
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned())
        .unwrap_or_default();
    let mut parts = v.split('.').map(|p| p.parse::<u32>().unwrap_or(0));
    (parts.next().unwrap_or(0), parts.next().unwrap_or(0)) >= (major, minor)
}

/// `parec`, PulseAudio's, which PipeWire's Pulse server answers too: no library linked,
/// so the app starts without either. It mixes down and resamples: the audio comes as the
/// fingerprint wants it.
#[cfg(target_os = "linux")]
fn run(stop: &AtomicBool, tx: &Tx) -> Result<(), Problem> {
    use std::io::Read;
    use std::process::{Command, Stdio};

    let rate = super::signature::SAMPLE_RATE;
    // Not installed (pulseaudio-utils; libpulse on Arch).
    let mut child = Command::new("parec")
        .args([
            "--device=@DEFAULT_MONITOR@",
            "--raw",
            "--format=float32le",
            "--channels=1",
            "--latency-msec=50",
            "--client-name=ytm-rs",
        ])
        .arg(format!("--rate={rate}"))
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| failed(format!("parec: {e}"), Problem::Unsupported))?;
    let mut out = child.stdout.take().ok_or(Problem::Unsupported)?;
    log::info!("recognize: capturing {rate} Hz, 1 channel, f32");
    let _ = tx.send(Event::Rate(rate, 1));
    let audio = tx.clone();
    // Reads until parec is gone: 50 ms at a time.
    let reader = std::thread::spawn(move || {
        let mut buf = vec![0u8; rate as usize / 20 * 4];
        while out.read_exact(&mut buf).is_ok() {
            let _ = audio.send(Event::Audio(
                buf.as_chunks::<4>()
                    .0
                    .iter()
                    .map(|b| f32::from_le_bytes(*b))
                    .collect(),
            ));
        }
    });
    let done = loop {
        if stop.load(Ordering::Relaxed) {
            break Ok(());
        }
        // No sound server, or no output to listen to.
        if let Ok(Some(status)) = child.try_wait() {
            let mut why = String::new();
            let _ = child.stderr.take().map(|mut e| e.read_to_string(&mut why));
            break Err(failed(
                format!("parec {status}: {}", why.trim()),
                Problem::NoDevice,
            ));
        }
        std::thread::sleep(TICK);
    };
    let _ = child.kill();
    let _ = child.wait();
    let _ = reader.join();
    done
}
#[cfg(not(any(windows, target_os = "android", target_os = "ios", target_os = "macos", target_os = "linux")))]
fn run(_stop: &AtomicBool, _tx: &Tx) -> Result<(), Problem> {
    Err(Problem::Unsupported)
}

#[cfg(any(windows, target_os = "android", target_os = "ios", target_os = "macos", target_os = "linux"))]
fn failed(e: impl std::fmt::Display, p: Problem) -> Problem {
    log::warn!("recognize: capture: {e}");
    p
}

/// Interleaved frames as mono: the front left and right, which is where stereo music plays
/// on a surround output too (rodio's mono would keep the left alone).
#[cfg(any(windows, target_os = "android", target_os = "ios", target_os = "macos"))]
fn mono<T: Copy>(data: &[T], channels: usize) -> Vec<f32>
where
    f32: cpal::FromSample<T>,
{
    use cpal::FromSample;
    match channels {
        0 => Vec::new(),
        1 => data.iter().map(|&s| f32::from_sample_(s)).collect(),
        n => data
            .chunks_exact(n)
            .map(|f| (f32::from_sample_(f[0]) + f32::from_sample_(f[1])) / 2.0)
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ios_startup_route_recovery_is_bounded_and_each_run_is_fresh() {
        let first=IosCaptureStart::new(true);
        assert!(!first.accept_audio(true)); // warm-up buffers are deliberately discarded
        assert!(first.route_error(true,Some("Audio route changed")));
        assert!(first.retry_requested());
        assert!(!first.fail());
        first.enable_audio();
        assert!(!first.accept_audio(true)); // stale input cannot escape rebuilt unit
        let retry=IosCaptureStart::new(false);
        assert!(!retry.route_error(true,Some("Audio route changed")));
        retry.enable_audio();
        assert!(retry.accept_audio(true));
        assert!(retry.fail());
        assert!(!retry.accept_audio(true));
        let second=IosCaptureStart::new(true);
        assert!(!second.route_error(false,Some("Audio route changed")));
        assert!(!second.route_error(true,Some("Audio media services were reset")));
        second.enable_audio();
        assert!(second.accept_audio(true));
        assert!(!second.route_error(true,Some("Audio route changed")));
        assert!(second.fail());
        assert!(!second.fail());
    }

    #[test]
    fn ios_startup_warmup_cancellation_is_immediate() {
        let stop=AtomicBool::new(true);
        assert!(!wait_route_settle(&stop,Duration::from_millis(120)));
        assert!(wait_route_settle(&AtomicBool::new(false),Duration::ZERO));
    }

    /// Records a second of what plays (silence will do, but not on Windows, where WASAPI
    /// sends nothing for it), and stops when asked. Run alone:
    /// `cargo test --bin ytm-rs -- --ignored recognize::capture::tests::records --nocapture`
    #[test]
    #[ignore]
    fn records() {
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        let stop = std::sync::Arc::new(AtomicBool::new(false));
        let recording = stop.clone();
        let t = std::thread::spawn(move || record(&recording, &tx));
        std::thread::sleep(Duration::from_secs(1));
        stop.store(true, Ordering::Relaxed);
        t.join().unwrap();
        let (mut rate, mut channels, mut samples) = (0, 0, 0);
        while let Ok(e) = rx.try_recv() {
            match e {
                Event::Rate(r, c) => (rate, channels) = (r, c),
                Event::Audio(a) => samples += a.len(),
                Event::Failed(p) => panic!("{p:?}"),
            }
        }
        println!("{samples} samples at {rate} Hz from {channels} channels");
        assert!(
            rate > 0 && samples as u32 > rate / 2,
            "{samples} samples at {rate} Hz"
        );
    }

    #[cfg(any(windows, target_os = "android", target_os = "ios", target_os = "macos"))]
    #[test]
    fn mono_is_the_front_pair() {
        // 5.1: front left, front right, center, LFE, back left, back right.
        let frames = [
            0.2f32, 0.4, 0.9, 0.9, 0.9, 0.9, -0.2, 0.0, 0.0, 0.0, 0.0, 0.0,
        ];
        let m = mono(&frames, 6);
        assert_eq!(m.len(), 2);
        assert!((m[0] - 0.3).abs() < 1e-6 && (m[1] + 0.1).abs() < 1e-6);
        assert_eq!(mono(&[0.5f32, -0.5], 1), vec![0.5, -0.5]);
        assert!((mono(&[i16::MIN, i16::MIN], 2)[0] + 1.0).abs() < 1e-6);
    }
}
