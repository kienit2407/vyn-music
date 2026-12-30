//! Measured listening on this device. No account, artwork URLs, or history
//! estimates. A suspended UI cannot prove playback elapsed there, so omit gaps.
use serde::{Deserialize, Serialize};
use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::{self, Read, Write},
    path::{Path, PathBuf},
    thread::JoinHandle,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

const FILE: &str = "mobile-recap-v1.json";
const VERSION: u32 = 1;
const KEEP_DAYS: u64 = 365;
const DAY_MS: u64 = 86_400_000;
const MAX_ROWS: usize = 2048;
const MAX_BYTES: u64 = 5 * 1024 * 1024;
const MAX_GAP: u64 = 3000;
const CLOCK_TOLERANCE: u64 = 250;
const WRITE_EVERY: Duration = Duration::from_secs(30);

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) enum Period {
    Week,
    #[default]
    Month,
    Year,
}
impl Period {
    pub(super) const ALL: [Self; 3] = [Self::Week, Self::Month, Self::Year];
    fn days(self) -> u64 {
        match self {
            Self::Week => 7,
            Self::Month => 30,
            Self::Year => KEEP_DAYS,
        }
    }
}

pub(super) fn today() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
        / 86_400
}

#[derive(Clone, Copy, Debug)]
pub(super) struct Sample {
    pub generation: u64,
    pub seek_token: u64,
    pub clock_ms: u64,
    pub position_ms: u64,
    pub speed: f32,
    pub day: u64,
}

#[derive(Default)]
struct Meter {
    last: Option<Sample>,
}
impl Meter {
    fn observe(&mut self, point: Option<Sample>) -> u64 {
        let Some(p) = point.filter(|p| p.generation != 0 && p.speed.is_finite() && p.speed > 0.0)
        else {
            self.last = None;
            return 0;
        };
        let Some(last) = self.last else {
            self.last = Some(p);
            return 0;
        };
        let elapsed = p.clock_ms.saturating_sub(last.clock_ms);
        if p.generation != last.generation
            || p.seek_token != last.seek_token
            || p.speed.to_bits() != last.speed.to_bits()
            || p.day != last.day
            || p.clock_ms < last.clock_ms
            || elapsed > MAX_GAP
            || p.position_ms < last.position_ms
        {
            self.last = Some(p);
            return 0;
        }
        // The decoder publishes position in ~100ms steps. Keep the last advance's
        // timestamp across identical samples; otherwise each frame undercounts.
        if p.position_ms == last.position_ms {
            return 0;
        }
        self.last = Some(p);
        let heard = ((p.position_ms - last.position_ms) as f64 / p.speed as f64).round() as u64;
        // Reject discontinuous clocks, including a skip-silence jump or an
        // unacknowledged seek. Never credit more than witnessed wall time.
        if heard > elapsed.saturating_add(CLOCK_TOLERANCE) {
            return 0;
        }
        heard.min(elapsed)
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct TrackTime {
    title: String,
    artists: Vec<String>,
    ms: u64,
}
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct Day {
    total_ms: u64,
    tracks: BTreeMap<String, TrackTime>,
    limited: bool,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
struct Disk {
    version: u32,
    days: BTreeMap<u64, Day>,
}
impl Default for Disk {
    fn default() -> Self {
        Self {
            version: VERSION,
            days: BTreeMap::new(),
        }
    }
}
fn local_id(id: &str) -> bool {
    id.strip_prefix("device-audio-")
        .is_some_and(|h| h.len() == 64 && h.bytes().all(|b| b.is_ascii_hexdigit()))
}
fn clean(text: &str, limit: usize) -> String {
    text.chars()
        .filter(|c| !c.is_control())
        .take(limit)
        .collect::<String>()
        .trim()
        .to_owned()
}
fn artists(names: impl Iterator<Item = String>) -> Vec<String> {
    let mut result = Vec::new();
    for name in names.take(16) {
        let name = clean(&name, 64);
        if !name.is_empty()
            && !result
                .iter()
                .any(|x: &String| x.to_lowercase() == name.to_lowercase())
        {
            result.push(name);
            if result.len() == 4 {
                break;
            }
        }
    }
    result
}
impl Disk {
    fn valid(&self) -> bool {
        self.version == VERSION
            && self.days.len() <= KEEP_DAYS as usize
            && self.days.values().map(|d| d.tracks.len()).sum::<usize>() <= MAX_ROWS
            && self.days.values().all(|d| {
                d.total_ms <= DAY_MS
                    && d.tracks.iter().all(|(id, t)| {
                        local_id(id)
                            && t.title.chars().count() <= 96
                            && t.artists.len() <= 4
                            && t.artists.iter().all(|a| a.chars().count() <= 64)
                            && t.ms <= d.total_ms
                    })
                    && d.tracks.values().map(|t| t.ms).sum::<u64>() <= d.total_ms
            })
    }

    fn add(
        &mut self,
        day: u64,
        id: &str,
        title: &str,
        names: impl Iterator<Item = String>,
        ms: u64,
    ) {
        if ms == 0 || !local_id(id) {
            return;
        }
        let cutoff = day.saturating_sub(KEEP_DAYS - 1);
        self.days.retain(|&d, _| d >= cutoff);
        // If the device date was set backwards, do not start an unbounded set of dates.
        if self.days.len() >= KEEP_DAYS as usize && !self.days.contains_key(&day) {
            return;
        }
        let rows = self.days.values().map(|d| d.tracks.len()).sum::<usize>();
        let d = self.days.entry(day).or_default();
        let ms = ms.min(DAY_MS.saturating_sub(d.total_ms));
        d.total_ms += ms;
        if ms == 0 {
            return;
        }
        if let Some(t) = d.tracks.get_mut(id) {
            t.ms += ms;
            return;
        }
        if rows >= MAX_ROWS {
            // The total is still exact even when a rare, very large listening
            // collection no longer fits the ranking budget.
            d.limited = true;
            return;
        }
        d.tracks.insert(
            id.to_owned(),
            TrackTime {
                title: clean(title, 96),
                artists: artists(names),
                ms,
            },
        );
    }

    fn summary(&self, day: u64, period: Period) -> Summary {
        let from = day.saturating_sub(period.days() - 1);
        let mut s = Summary::default();
        let mut tracks = BTreeMap::<String, TrackTime>::new();
        let mut performers = BTreeMap::<String, (String, u64)>::new();
        for (_, d) in self.days.range(from..=day) {
            s.total_ms += d.total_ms;
            s.limited |= d.limited;
            for (id, t) in &d.tracks {
                let row = tracks.entry(id.clone()).or_insert_with(|| TrackTime {
                    title: t.title.clone(),
                    artists: t.artists.clone(),
                    ms: 0,
                });
                row.ms += t.ms;
                // Shared credit keeps artist totals additive rather than
                // counting a collaboration's full time for each performer.
                let n = t.artists.len() as u64;
                if n == 0 {
                    continue;
                }
                for (i, name) in t.artists.iter().enumerate() {
                    let a = performers
                        .entry(name.to_lowercase())
                        .or_insert((name.clone(), 0));
                    a.1 += t.ms / n + u64::from((i as u64) < t.ms % n);
                }
            }
        }
        s.tracks = tracks
            .into_values()
            .map(|t| Rank {
                title: t.title,
                subtitle: t.artists.join(", "),
                ms: t.ms,
            })
            .collect();
        s.artists = performers
            .into_values()
            .map(|(title, ms)| Rank {
                title,
                subtitle: String::new(),
                ms,
            })
            .collect();
        for rows in [&mut s.tracks, &mut s.artists] {
            rows.sort_by(|a, b| b.ms.cmp(&a.ms).then_with(|| a.title.cmp(&b.title)));
            rows.truncate(5);
        }
        s
    }
}

#[derive(Clone, Debug, Default)]
pub(super) struct Summary {
    pub total_ms: u64,
    pub limited: bool,
    pub tracks: Vec<Rank>,
    pub artists: Vec<Rank>,
}
#[derive(Clone, Debug)]
pub(super) struct Rank {
    pub title: String,
    pub subtitle: String,
    pub ms: u64,
}

fn load(path: &Path) -> io::Result<Disk> {
    let file = match File::open(path) {
        Ok(f) => f,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Disk::default()),
        Err(e) => return Err(e),
    };
    let mut bytes = Vec::new();
    file.take(MAX_BYTES + 1).read_to_end(&mut bytes)?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err(io::Error::other("recap size"));
    }
    let disk: Disk = serde_json::from_slice(&bytes).map_err(io::Error::other)?;
    if disk.valid() {
        Ok(disk)
    } else {
        Err(io::Error::other("recap format"))
    }
}
fn save(path: &Path, disk: &Disk) -> io::Result<()> {
    let bytes = serde_json::to_vec(disk).map_err(io::Error::other)?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err(io::Error::other("recap size"));
    }
    let tmp = path.with_extension("json.tmp");
    let result = (|| {
        let mut file = File::create(&tmp)?;
        file.write_all(&bytes)?;
        file.sync_all()?;
        fs::rename(&tmp, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    result
}

pub(super) struct Store {
    path: PathBuf,
    disk: Disk,
    meter: Meter,
    origin: Instant,
    dirty: bool,
    load_error: bool,
    write_error: bool,
    writer: Option<JoinHandle<io::Result<()>>>,
    last_write: Instant,
    last_view: Option<(Instant, u64, Period, Summary)>,
    pub period: Period,
}
impl Store {
    pub(super) fn load(dir: &Path) -> Self {
        let path = dir.join(FILE);
        let (mut disk, load_error) = match load(&path) {
            Ok(d) => (d, false),
            Err(_) => (Disk::default(), true),
        };
        let before = disk.days.len();
        let cutoff = today().saturating_sub(KEEP_DAYS - 1);
        disk.days.retain(|&day, _| day >= cutoff);
        let pruned = before != disk.days.len();
        let now = Instant::now();
        Self {
            path,
            disk,
            meter: Meter::default(),
            origin: now,
            dirty: pruned,
            load_error,
            write_error: false,
            writer: None,
            last_write: if pruned {
                now.checked_sub(WRITE_EVERY).unwrap_or(now)
            } else {
                now
            },
            last_view: None,
            period: Period::default(),
        }
    }
    pub(super) fn clock_ms(&self) -> u64 {
        self.origin.elapsed().as_millis() as u64
    }
    pub(super) fn load_error(&self) -> bool {
        self.load_error
    }
    pub(super) fn write_error(&self) -> bool {
        self.write_error
    }

    pub(super) fn observe(&mut self, sample: Option<Sample>, track: Option<&crate::model::Track>) {
        if self.load_error {
            return;
        }
        let prior = self.meter.last;
        let sample = sample.filter(|_| track.is_some_and(|t| local_id(&t.id)));
        let ms = self.meter.observe(sample);
        if let (Some(p), Some(t)) = (sample, track)
            && ms > 0
        {
            self.disk.add(
                p.day,
                &t.id,
                &t.title,
                t.artists.iter().map(|a| a.name.clone()),
                ms,
            );
            self.dirty = true;
        }
        let boundary =
            prior.is_some_and(|last| sample.is_none_or(|p| p.generation != last.generation));
        self.checkpoint(boundary);
    }

    pub(super) fn checkpoint(&mut self, force: bool) {
        if self.writer.as_ref().is_some_and(|w| w.is_finished()) {
            let ok = self
                .writer
                .take()
                .unwrap()
                .join()
                .ok()
                .is_some_and(|r| r.is_ok());
            self.write_error = !ok;
            self.dirty |= !ok;
        }
        if self.load_error
            || !self.dirty
            || self.writer.is_some()
            || (!force && self.last_write.elapsed() < WRITE_EVERY)
        {
            return;
        }
        let disk = self.disk.clone();
        let path = self.path.clone();
        match std::thread::Builder::new()
            .name("recap-save".into())
            .spawn(move || save(&path, &disk))
        {
            Ok(w) => {
                self.writer = Some(w);
                self.dirty = false;
            }
            Err(_) => self.write_error = true,
        }
        self.last_write = Instant::now();
    }
    pub(super) fn summary(&mut self, day: u64) -> Summary {
        if let Some((at, d, p, s)) = &self.last_view
            && at.elapsed() < Duration::from_secs(1)
            && *d == day
            && *p == self.period
        {
            return s.clone();
        }
        let summary = self.disk.summary(day, self.period);
        self.last_view = Some((Instant::now(), day, self.period, summary.clone()));
        summary
    }
}
impl Drop for Store {
    fn drop(&mut self) {
        // No concurrent write: allow the in-flight atomic snapshot to finish,
        // then preserve any elapsed data observed since it was queued.
        if let Some(w) = self.writer.take() {
            self.dirty |= !w.join().ok().is_some_and(|r| r.is_ok());
        }
        if !self.load_error && self.dirty {
            let _ = save(&self.path, &self.disk);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn point(generation: u64, token: u64, at: u64, pos: u64, speed: f32) -> Sample {
        Sample {
            generation,
            seek_token: token,
            clock_ms: at,
            position_ms: pos,
            speed,
            day: 1000,
        }
    }
    #[test]
    fn measured_time_speed_pause_seek_and_gap() {
        let mut m = Meter::default();
        assert_eq!(m.observe(Some(point(1, 0, 0, 1000, 1.0))), 0);
        assert_eq!(m.observe(Some(point(1, 0, 30, 1000, 1.0))), 0);
        assert_eq!(m.observe(Some(point(1, 0, 100, 1100, 1.0))), 100);
        assert_eq!(m.observe(Some(point(1, 1, 130, 90_000, 1.0))), 0);
        assert_eq!(m.observe(Some(point(1, 1, 230, 90_100, 1.0))), 100);
        assert_eq!(m.observe(None), 0);
        assert_eq!(m.observe(Some(point(1, 1, 10_000, 90_100, 1.0))), 0);
        assert_eq!(m.observe(Some(point(1, 1, 10_100, 90_200, 1.0))), 100);
        assert_eq!(m.observe(Some(point(1, 1, 10_200, 90_400, 2.0))), 0);
        assert_eq!(m.observe(Some(point(1, 1, 10_300, 90_600, 2.0))), 100);
        assert_eq!(m.observe(Some(point(1, 1, 20_000, 110_000, 2.0))), 0);
        assert_eq!(m.observe(Some(point(1, 1, 20_100, 200_000, 2.0))), 0);
        assert_eq!(m.observe(Some(point(2, 1, 20_200, 0, 2.0))), 0);
    }
    #[test]
    fn exact_totals_periods_and_artist_credit() {
        let mut d = Disk::default();
        let a = format!("device-audio-{}", "a".repeat(64));
        let b = format!("device-audio-{}", "b".repeat(64));
        d.add(
            1000,
            &a,
            "Synthetic A",
            ["Alpha".into(), "Beta".into(), "alpha".into()].into_iter(),
            101,
        );
        d.add(994, &a, "Synthetic A", ["Alpha".into()].into_iter(), 200);
        d.add(992, &b, "Synthetic B", ["Beta".into()].into_iter(), 400);
        d.add(1000, "remoteonly1", "No audio", std::iter::empty(), 10_000);
        let week = d.summary(1000, Period::Week);
        assert_eq!(week.total_ms, 301);
        assert_eq!(week.tracks[0].ms, 301);
        assert_eq!(week.artists.iter().map(|a| a.ms).sum::<u64>(), 301);
        assert_eq!(d.summary(1000, Period::Month).total_ms, 701);
        assert!(d.valid());
        d.add(1400, &a, "Synthetic", std::iter::empty(), 100);
        assert_eq!(d.summary(1400, Period::Year).total_ms, 100);
    }
    #[test]
    fn cold_restart_no_old_clock_and_atomic_data() {
        let dir = std::env::temp_dir().join(format!("vyn-recap-test-{}", std::process::id()));
        let _ = fs::create_dir_all(&dir);
        let path = dir.join(FILE);
        let mut d = Disk::default();
        let id = format!("device-audio-{}", "c".repeat(64));
        let day = today();
        d.add(
            day.saturating_sub(365),
            &id,
            "Older",
            ["Artist".into()].into_iter(),
            99,
        );
        d.add(day, &id, "Synthetic", ["Artist".into()].into_iter(), 577);
        save(&path, &d).unwrap();
        let mut store = Store::load(&dir);
        assert_eq!(store.summary(day).total_ms, 577);
        assert_eq!(store.meter.observe(Some(point(5, 0, 0, 50_000, 1.0))), 0);
        drop(store);
        fs::write(&path, b"not json").unwrap();
        let invalid = Store::load(&dir);
        assert!(invalid.load_error());
        drop(invalid);
        assert_eq!(fs::read(&path).unwrap(), b"not json");
        fs::remove_dir_all(dir).unwrap();
    }
}
