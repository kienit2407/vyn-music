//! Explicit remembered sound for a song. Device-local effect settings only.
use std::{
    collections::BTreeMap,
    fs,
    io::{self, Write},
    path::Path,
};

const FILE: &str = "mobile-song-sound.json";
const LIMIT: usize = 500;
const MAX_FILE: u64 = 2 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub(super) struct Sound {
    pub eq_on: bool,
    pub eq_gains: [f32; 10],
    pub eq_no_clip: bool,
    pub tempo_on: bool,
    pub speed: f32,
    pub keep_pitch: bool,
    pub transpose: i32,
    pub reverb: u8,
    pub room: String,
}

impl Default for Sound {
    fn default() -> Self {
        Self {
            eq_on: false,
            eq_gains: [0.0; 10],
            eq_no_clip: true,
            tempo_on: false,
            speed: 1.0,
            keep_pitch: true,
            transpose: 0,
            reverb: 0,
            room: "room".to_owned(),
        }
    }
}

impl Sound {
    pub fn bounded(mut self) -> Self {
        let finite = |v: f32, fallback: f32| if v.is_finite() { v } else { fallback };
        self.eq_gains = self.eq_gains.map(|v| finite(v, 0.0).clamp(-12.0, 12.0));
        self.speed = finite(self.speed, 1.0).clamp(0.5, 2.0);
        self.transpose = self
            .transpose
            .clamp(-12, 12)
            .max(crate::audio::tempo::lowest_semitones(
                self.speed,
                self.keep_pitch,
            ));
        self.reverb = self.reverb.min(100);
        if !matches!(self.room.as_str(), "room" | "hall" | "big_hall") {
            self.room = "room".to_owned();
        }
        self
    }

    /// Apply this track's tempo to its own source, including during a handoff.
    pub fn apply_speed(&self, speed: &crate::audio::tempo::Speed, jam: bool) {
        let normal = jam || !self.tempo_on;
        speed.set(if normal { 1.0 } else { self.speed });
        speed.set_keep_pitch(self.keep_pitch);
        speed.set_pitch(if normal {
            0
        } else {
            self.transpose.max(crate::audio::tempo::lowest_semitones(
                self.speed,
                self.keep_pitch,
            ))
        });
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Vibe {
    Normal,
    Slowed,
    Daycore,
    Nightcore,
    SpedUp,
}

impl Vibe {
    pub const ALL: [Self; 5] = [
        Self::Normal,
        Self::Slowed,
        Self::Daycore,
        Self::Nightcore,
        Self::SpedUp,
    ];

    pub fn label(self) -> &'static str {
        match self {
            Self::Normal => crate::tr!("mobile-vibe-normal"),
            Self::Slowed => crate::tr!("mobile-vibe-slowed"),
            Self::Daycore => crate::tr!("mobile-vibe-daycore"),
            Self::Nightcore => crate::tr!("mobile-vibe-nightcore"),
            Self::SpedUp => crate::tr!("mobile-vibe-sped-up"),
        }
    }

    /// Accurate speed/pitch/reverb presets using the DSP already shipped in Vyn.
    /// A separate bass filter is not emulated: the real EQ preset is independent.
    pub fn apply(self, mut sound: Sound) -> Sound {
        sound.tempo_on = true;
        sound.transpose = 0;
        (sound.speed, sound.keep_pitch, sound.reverb, sound.room) = match self {
            Self::Normal => (1.0, true, 0, "room".to_owned()),
            Self::Slowed => (0.85, false, 55, "hall".to_owned()),
            Self::Daycore => (0.75, false, 65, "big_hall".to_owned()),
            Self::Nightcore => (1.25, false, 0, "room".to_owned()),
            Self::SpedUp => (1.15, true, 10, "room".to_owned()),
        };
        sound.bounded()
    }
}

fn valid_id(id: &str) -> bool {
    crate::jam::is_video_id(id)
        || id
            .strip_prefix("device-audio-")
            .is_some_and(|h| h.len() == 64 && h.bytes().all(|b| b.is_ascii_hexdigit()))
}

/// Earlier mobile versions saved only the three EQ fields. Missing effects keep
/// using the listener's usual speed, transpose and reverb.
#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
struct SavedSound {
    on: bool,
    gains: [f32; 10],
    no_clip: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    effects: Option<Effects>,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
struct Effects {
    tempo_on: bool,
    speed: f32,
    keep_pitch: bool,
    transpose: i32,
    reverb: u8,
    room: String,
}

impl Effects {
    fn from_live(sound: &Sound) -> Self {
        Self {
            tempo_on: sound.tempo_on,
            speed: sound.speed,
            keep_pitch: sound.keep_pitch,
            transpose: sound.transpose,
            reverb: sound.reverb,
            room: sound.room.clone(),
        }
    }

    fn apply(&self, sound: &mut Sound) {
        sound.tempo_on = self.tempo_on;
        sound.speed = self.speed;
        sound.keep_pitch = self.keep_pitch;
        sound.transpose = self.transpose;
        sound.reverb = self.reverb;
        sound.room.clone_from(&self.room);
    }
}

impl SavedSound {
    fn from_live(sound: &Sound) -> Self {
        Self {
            on: sound.eq_on,
            gains: sound.eq_gains,
            no_clip: sound.eq_no_clip,
            effects: Some(Effects::from_live(sound)),
        }
        .bounded()
    }

    fn bounded(mut self) -> Self {
        self.gains = self.gains.map(|v| {
            if v.is_finite() {
                v.clamp(-12.0, 12.0)
            } else {
                0.0
            }
        });
        if let Some(effects) = &self.effects {
            let mut sound = Sound::default();
            effects.apply(&mut sound);
            self.effects = Some(Effects::from_live(&sound.bounded()));
        }
        self
    }

    fn apply(&self, mut live: Sound) -> Sound {
        live.eq_on = self.on;
        live.eq_gains = self.gains;
        live.eq_no_clip = self.no_clip;
        if let Some(effects) = &self.effects {
            effects.apply(&mut live);
        }
        live
    }
}

#[derive(Default)]
pub(super) struct Store {
    saved: BTreeMap<String, SavedSound>,
    current: Option<String>,
    /// Settings on entering this track, restored on moving to another song.
    baseline: Option<Sound>,
    overriding: bool,
}

impl Store {
    pub fn load(dir: &Path) -> Self {
        let path = dir.join(FILE);
        let saved: BTreeMap<String, SavedSound> = fs::metadata(&path)
            .ok()
            .filter(|m| m.len() <= MAX_FILE)
            .and_then(|_| fs::read(&path).ok())
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        Self {
            saved: saved
                .into_iter()
                .filter(|(id, _)| valid_id(id))
                .take(LIMIT)
                .map(|(id, s)| (id, s.bounded()))
                .collect(),
            ..Self::default()
        }
    }

    pub fn remembered(&self, id: &str) -> bool {
        self.saved.contains_key(id)
    }

    pub fn needs_enter(&self, id: Option<&str>, jam: bool) -> bool {
        self.current.as_deref() != id
            || self.overriding != (!jam && id.is_some_and(|id| self.remembered(id)))
    }

    pub fn usual(&self, live: &Sound) -> Sound {
        let mut usual = live.clone();
        if let Some(base) = self.baseline.as_ref().filter(|_| self.overriding) {
            usual.eq_on = base.eq_on;
            usual.eq_gains = base.eq_gains;
            usual.eq_no_clip = base.eq_no_clip;
            if self
                .current
                .as_ref()
                .and_then(|id| self.saved.get(id))
                .is_some_and(|s| s.effects.is_some())
            {
                Effects::from_live(base).apply(&mut usual);
            }
        }
        usual
    }

    pub fn for_track(&self, id: &str, live: &Sound, jam: bool) -> Sound {
        if self.current.as_deref() == Some(id) && self.overriding && !jam {
            return live.clone();
        }
        let usual = self.usual(live);
        if jam {
            return usual;
        }
        self.saved
            .get(id)
            .map_or(usual.clone(), |saved| saved.apply(usual))
    }

    pub fn enter(&mut self, id: &str, live: &Sound, jam: bool) -> Sound {
        if !self.needs_enter(Some(id), jam) {
            return live.clone();
        }
        let usual = self.usual(live);
        self.current = Some(id.to_owned());
        self.baseline = Some(usual.clone());
        let saved = if jam { None } else { self.saved.get(id) };
        self.overriding = saved.is_some();
        saved.map_or_else(|| usual.clone(), |eq| eq.apply(usual.clone()))
    }

    pub fn leave(&mut self, live: &Sound) -> Sound {
        let usual = self.usual(live);
        self.current = None;
        self.baseline = None;
        self.overriding = false;
        usual
    }

    pub fn remember(&mut self, dir: &Path, id: &str, live: &Sound) -> io::Result<()> {
        if !valid_id(id) {
            return Err(io::Error::other("invalid track"));
        }
        let mut saved = self.saved.clone();
        if !saved.contains_key(id) && saved.len() >= LIMIT {
            return Err(io::Error::other("remembered sound limit reached"));
        }
        saved.insert(id.to_owned(), SavedSound::from_live(live));
        persist(dir, &saved)?;
        self.saved = saved;
        if self.current.as_deref() != Some(id) || self.baseline.is_none() {
            self.current = Some(id.to_owned());
            self.baseline = Some(live.clone());
        }
        self.overriding = true;
        Ok(())
    }

    pub fn forget(&mut self, dir: &Path, id: &str, live: &Sound) -> io::Result<Sound> {
        let usual = self.usual(live);
        let mut saved = self.saved.clone();
        saved.remove(id);
        persist(dir, &saved)?;
        self.saved = saved;
        if self.current.as_deref() == Some(id) {
            self.overriding = false;
            self.baseline = Some(usual.clone());
            Ok(usual)
        } else {
            Ok(live.clone())
        }
    }
}

fn persist(dir: &Path, saved: &BTreeMap<String, SavedSound>) -> io::Result<()> {
    let bytes = serde_json::to_vec(saved).map_err(io::Error::other)?;
    if bytes.len() as u64 > MAX_FILE {
        return Err(io::Error::other("remembered sound data exceeds limit"));
    }
    let path = dir.join(FILE);
    let tmp = path.with_extension("json.tmp");
    let result = (|| {
        let mut file = fs::File::create(&tmp)?;
        file.write_all(&bytes)?;
        file.sync_all()?;
        fs::rename(&tmp, &path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vibes_use_real_bounded_effect_parameters() {
        let mut base = Sound::default();
        base.eq_on = true;
        base.eq_gains[0] = 6.0;
        for (vibe, rate, keep, reverb) in [
            (Vibe::Normal, 1.0, true, 0),
            (Vibe::Slowed, 0.85, false, 55),
            (Vibe::Daycore, 0.75, false, 65),
            (Vibe::Nightcore, 1.25, false, 0),
            (Vibe::SpedUp, 1.15, true, 10),
        ] {
            let s = vibe.apply(base.clone());
            assert_eq!(
                (s.speed, s.keep_pitch, s.transpose, s.reverb),
                (rate, keep, 0, reverb)
            );
            assert!(s.eq_on);
            assert_eq!(s.eq_gains[0], 6.0);
            let speed = crate::audio::tempo::Speed::default();
            s.apply_speed(&speed, false);
            assert_eq!(speed.get(), rate);
            assert_eq!(speed.keeps_pitch(), keep);
        }
        let mut invalid = base;
        invalid.speed = f32::NAN;
        invalid.eq_gains[0] = 100.0;
        invalid.transpose = -99;
        invalid.reverb = 255;
        invalid.room = "bad".into();
        let s = invalid.bounded();
        assert_eq!(
            (
                s.speed,
                s.eq_gains[0],
                s.transpose,
                s.reverb,
                s.room.as_str()
            ),
            (1.0, 12.0, -12, 100, "room")
        );
    }

    #[test]
    fn save_reload_restore_usual_speed_and_forget_this_song() {
        let dir = tempfile::tempdir().unwrap();
        let a = "aaa12345678";
        let b = "bbb12345678";
        let usual = Sound::default();
        let mut chosen = Vibe::Nightcore.apply(usual.clone());
        chosen.eq_on = true;
        chosen.eq_gains[0] = 6.0;
        let mut s = Store::load(dir.path());
        assert_eq!(s.enter(a, &usual, false), usual);
        s.remember(dir.path(), a, &chosen).unwrap();
        let restored = s.usual(&chosen);
        assert!(!restored.eq_on);
        assert_eq!(restored.eq_gains, [0.0; 10]);
        assert_eq!(restored.speed, usual.speed);
        assert_eq!(s.for_track(b, &chosen, false), usual);
        assert_eq!(s.enter(b, &chosen, false), restored);
        let mut s = Store::load(dir.path());
        let a_again = s.enter(a, &usual, false);
        assert!(a_again.eq_on);
        assert_eq!(a_again.eq_gains[0], 6.0);
        assert_eq!(a_again.speed, 1.25);
        assert_eq!(s.enter(a, &a_again, false), a_again); // resume / repeat
        assert_eq!(s.forget(dir.path(), a, &a_again).unwrap(), usual);
        assert!(!Store::load(dir.path()).remembered(a));
        assert!(!dir.path().join(FILE).with_extension("json.tmp").exists());
    }

    #[test]
    fn existing_eq_memory_uses_the_usual_speed() {
        let dir = tempfile::tempdir().unwrap();
        let id = "aaa12345678";
        fs::write(
            dir.path().join(FILE),
            r#"{"aaa12345678":{"on":true,"gains":[1,0,0,0,0,0,0,0,0,0],"no_clip":true}}"#,
        )
        .unwrap();
        let mut store = Store::load(dir.path());
        let usual = Vibe::Slowed.apply(Sound::default());
        let chosen = store.enter(id, &usual, false);
        assert_eq!(chosen.speed, usual.speed);
        assert_eq!(chosen.reverb, usual.reverb);
        assert_eq!(chosen.eq_gains[0], 1.0);
        assert_eq!(store.forget(dir.path(), id, &chosen).unwrap(), usual);
    }

    #[test]
    fn failed_write_does_not_claim_remembered_and_jam_restores_eq() {
        let dir = tempfile::tempdir().unwrap();
        let usual = Sound::default();
        let mut chosen = usual.clone();
        chosen.eq_on = true;
        chosen.eq_gains[1] = 5.0;
        let a = "aaa12345678";
        let mut s = Store::load(dir.path());
        assert!(s.remember(&dir.path().join("missing"), a, &chosen).is_err());
        assert!(!s.remembered(a));
        assert_eq!(s.enter(a, &usual, false), usual);
        s.remember(dir.path(), a, &chosen).unwrap();
        assert_eq!(s.enter(a, &chosen, true), usual);
        assert_eq!(s.enter(a, &usual, false), chosen);
        let speed = crate::audio::tempo::Speed::default();
        Vibe::Nightcore.apply(usual).apply_speed(&speed, true);
        assert_eq!(speed.get(), 1.0);
        assert_eq!(speed.pitch(), 1.0);
    }
}
