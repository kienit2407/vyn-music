//! User-selected audio stays in app-private storage; it never becomes an account upload.
use std::fs::File;
use std::io::{BufReader, Read, Write};
use std::path::Path;

use anyhow::{Context, Result, ensure};
use lofty::config::ParseOptions;
use lofty::file::{FileType, TaggedFile};
use lofty::prelude::*;
use sha2::{Digest, Sha256};

use super::{Entry, INDEX_WRITE, STATE, WRITING, persist_index, snapshot_index};
use crate::model::{Link, Track};

pub(crate) const MAX_BYTES: u64 = 128 * 1024 * 1024;
pub(crate) const PREFIX: &str = "device-audio-";

/// The picker has already copied the file into its private temporary directory.
pub(crate) fn import(source: &Path) -> Result<bool> {
    let bytes = std::fs::symlink_metadata(source)?;
    ensure!(
        bytes.is_file() && (1..=MAX_BYTES).contains(&bytes.len()),
        "file size or type"
    );
    let (ext, track, ms) = metadata(source)?;
    let root = {
        let st = STATE.read().unwrap();
        st.file
            .parent()
            .context("uninitialized library")?
            .to_owned()
    };
    // The download-folder preference can refer to a removable or previous sandbox.
    // Never use it (or the provider's display name) as a destination for device files.
    let base = root.canonicalize()?;
    let folder = root.join("Downloads").join("Imported");
    std::fs::create_dir_all(&folder)?;
    ensure!(
        folder.canonicalize()? == base.join("Downloads/Imported"),
        "invalid import folder"
    );
    let mut file = tempfile::Builder::new()
        .prefix("track-")
        .suffix(&format!(".{ext}"))
        .tempfile_in(&folder)?;
    let mut input = File::open(source)?.take(MAX_BYTES + 1);
    let mut hash = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    let mut total = 0;
    loop {
        let n = input.read(&mut buf)?;
        if n == 0 {
            break;
        }
        total += n as u64;
        ensure!(total <= MAX_BYTES, "file grew");
        hash.update(&buf[..n]);
        file.write_all(&buf[..n])?;
    }
    ensure!(total == bytes.len(), "incomplete file");
    let id = format!("{PREFIX}{:x}", hash.finalize());
    let _writing = WRITING.lock().unwrap_or_else(|e| e.into_inner());
    let _index = INDEX_WRITE.lock().unwrap_or_else(|e| e.into_inner());
    {
        let st = STATE.read().unwrap();
        if st.index.get(&id).is_some_and(|e| e.path.is_file()) {
            return Ok(false);
        }
    }
    file.as_file().sync_all()?;
    let track = Track {
        id: id.clone(),
        ..track
    };
    let entry = Entry {
        path: file.path().to_owned(),
        duration_ms: ms,
        loudness_db: None,
        stands_for: None,
        videos: Vec::new(),
        song: None,
        track: Some(track),
        list: None,
        kept_for: Vec::new(),
    };
    let (json, index_file) = snapshot_index(Some((&id, &entry)));
    let json = json?;
    let (_handle, own_copy) = file.keep()?;
    if let Err(e) = persist_index(&index_file, &json) {
        let _ = std::fs::remove_file(own_copy);
        return Err(e.into());
    }
    let mut st = STATE.write().unwrap();
    st.gone.remove(&id);
    st.index.insert(id.clone(), entry);
    st.saved.push(id);
    Ok(true)
}

/// Probe the contents, not the extension supplied by the document provider. Only
/// accept codecs already playable by the mobile engine; do not promise ALAC or Vorbis.
pub(crate) fn metadata(source: &Path) -> Result<(&'static str, Track, u64)> {
    let probe = lofty::probe::Probe::new(BufReader::new(File::open(source)?)).guess_file_type()?;
    let ty = probe.file_type();
    let mut input = probe.into_inner();
    let opts = ParseOptions::new().read_cover_art(false);
    let (ext, tagged): (_, TaggedFile) = match ty {
        Some(FileType::Mpeg) => {
            let f = lofty::mpeg::MpegFile::read_from(&mut input, opts)?;
            ensure!(
                *f.properties().layer() == lofty::mpeg::Layer::Layer3,
                "not MP3"
            );
            ("mp3", f.into())
        }
        Some(FileType::Mp4) => {
            let f = lofty::mp4::Mp4File::read_from(&mut input, opts)?;
            ensure!(
                f.properties().codec() == Some(lofty::mp4::Mp4Codec::AAC),
                "not AAC"
            );
            ("m4a", f.into())
        }
        Some(FileType::Opus) => (
            "opus",
            lofty::ogg::OpusFile::read_from(&mut input, opts)?.into(),
        ),
        _ => anyhow::bail!("unsupported audio"),
    };
    let ms = u64::try_from(tagged.properties().duration().as_millis())?;
    ensure!(ms > 0, "unknown duration");
    let tag = tagged.primary_tag().or_else(|| tagged.first_tag());
    let name = source
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("Audio");
    let text = |s: &str| -> String { s.chars().filter(|c| !c.is_control()).take(256).collect() };
    let link = |s: String| Link { name: s, id: None };
    let title = tag
        .and_then(|t| t.title())
        .map(|s| text(s.trim()))
        .filter(|s| !s.is_empty());
    let track = Track {
        title: title.unwrap_or_else(|| text(name)),
        artists: tag
            .and_then(|t| t.artist())
            .map(|s| link(text(s.trim())))
            .into_iter()
            .collect(),
        album: tag.and_then(|t| t.album()).map(|s| link(text(s.trim()))),
        track_nr: tag.and_then(|t| t.track()).and_then(|n| n.try_into().ok()),
        duration: Some((ms / 1000).min(u32::MAX as u64) as u32),
        ..Default::default()
    };
    Ok((ext, track, ms))
}

pub(super) fn cover(path: &Path) -> Option<Vec<u8>> {
    cover_with_limit(path,8*1024*1024)
}

pub(super) fn cover_with_limit(path:&Path,max:usize)->Option<Vec<u8>> {
    let tagged = lofty::probe::Probe::open(path)
        .ok()?
        .options(ParseOptions::new().read_properties(false))
        .read()
        .ok()?;
    let tag = tagged.primary_tag().or_else(|| tagged.first_tag())?;
    let image = tag
        .pictures()
        .iter()
        .find(|pic| pic.pic_type() == lofty::picture::PictureType::CoverFront)
        .or_else(|| tag.pictures().first())?;
    (image.data().len() <= max).then(|| image.data().to_vec())
}
