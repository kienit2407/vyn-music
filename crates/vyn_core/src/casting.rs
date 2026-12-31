//! Pure-Rust AirPlay & Chromecast discovery/control protocol core ported from
//! legacy `src/airplay.rs` and `src/chromecast.rs`.
//!
//! Zero paid SDK dependencies; parses mDNS TXT records (`_airplay._tcp`,
//! `_raop._tcp`, `_googlecast._tcp`) and constructs Chromecast CASTV2 JSON
//! media control messages.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

pub const MDNS_AIRPLAY_SERVICE: &str = "_airplay._tcp.local.";
pub const MDNS_RAOP_SERVICE: &str = "_raop._tcp.local.";
pub const MDNS_CHROMECAST_SERVICE: &str = "_googlecast._tcp.local.";

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CastProtocol {
    AirPlay,
    Chromecast,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiscoveredCastDevice {
    pub id: String,
    pub name: String,
    pub host: String,
    pub port: u16,
    pub protocol: CastProtocol,
    pub model: Option<String>,
}

/// Parses mDNS TXT `key=value` records into a normalized map.
pub fn parse_mdns_txt(entries: &[&str]) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    for entry in entries {
        if let Some((k, v)) = entry.split_once('=') {
            let key = k.trim().to_ascii_lowercase();
            if !key.is_empty() {
                map.insert(key, v.trim().to_owned());
            }
        }
    }
    map
}

/// Builds a [DiscoveredCastDevice] from Chromecast `_googlecast._tcp` TXT records.
pub fn parse_chromecast_discovery(
    host: &str,
    port: u16,
    txt: &[&str],
) -> Option<DiscoveredCastDevice> {
    let map = parse_mdns_txt(txt);
    let id = map.get("id")?.trim();
    let name = map.get("fn")?.trim();
    if id.is_empty() || name.is_empty() || host.trim().is_empty() || port == 0 {
        return None;
    }
    Some(DiscoveredCastDevice {
        id: format!("chromecast:{id}"),
        name: name.to_owned(),
        host: host.trim().to_owned(),
        port,
        protocol: CastProtocol::Chromecast,
        model: map.get("md").cloned(),
    })
}

/// Builds a [DiscoveredCastDevice] from AirPlay `_airplay._tcp` / `_raop._tcp` TXT records.
pub fn parse_airplay_discovery(
    instance_name: &str,
    host: &str,
    port: u16,
    txt: &[&str],
) -> Option<DiscoveredCastDevice> {
    let map = parse_mdns_txt(txt);
    let id = map
        .get("deviceid")
        .map(String::as_str)
        .unwrap_or(instance_name)
        .trim();
    // Strip RAOP "<MAC>@" prefix if present.
    let display = instance_name
        .split_once('@')
        .map_or(instance_name, |(_, rest)| rest)
        .trim();
    if id.is_empty() || display.is_empty() || host.trim().is_empty() || port == 0 {
        return None;
    }
    Some(DiscoveredCastDevice {
        id: format!("airplay:{id}"),
        name: display.to_owned(),
        host: host.trim().to_owned(),
        port,
        protocol: CastProtocol::AirPlay,
        model: map.get("model").or_else(|| map.get("am")).cloned(),
    })
}

/// Builds a Chromecast `urn:x-cast:com.google.cast.media` LOAD payload.
pub fn build_chromecast_load_payload(
    request_id: u64,
    stream_url: &str,
    content_type: &str,
    title: &str,
    artist: &str,
    start_secs: f64,
) -> Value {
    json!({
        "type": "LOAD",
        "requestId": request_id,
        "autoplay": true,
        "currentTime": start_secs.max(0.0),
        "media": {
            "contentId": stream_url,
            "streamType": "BUFFERED",
            "contentType": content_type,
            "metadata": {
                "metadataType": 3,
                "title": title,
                "artist": artist,
            }
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_chromecast_and_airplay_mdns_records() {
        let cc = parse_chromecast_discovery(
            "192.168.1.42",
            8009,
            &["id=abc123", "fn=Living Room TV", "md=Chromecast Ultra"],
        )
        .unwrap();
        assert_eq!(cc.id, "chromecast:abc123");
        assert_eq!(cc.name, "Living Room TV");
        assert_eq!(cc.protocol, CastProtocol::Chromecast);

        let ap = parse_airplay_discovery(
            "AABBCCDDEEFF@Studio HomePod",
            "192.168.1.50",
            7000,
            &["deviceid=AA:BB:CC:DD:EE:FF", "model=AudioAccessory5,1"],
        )
        .unwrap();
        assert_eq!(ap.id, "airplay:AA:BB:CC:DD:EE:FF");
        assert_eq!(ap.name, "Studio HomePod");
        assert_eq!(ap.protocol, CastProtocol::AirPlay);

        let load = build_chromecast_load_payload(
            7,
            "http://192.168.1.10:8080/track.m4a",
            "audio/mp4",
            "Midnight Study",
            "Vyn Band",
            12.5,
        );
        assert_eq!(load["type"], "LOAD");
        assert_eq!(load["media"]["metadata"]["title"], "Midnight Study");
    }
}
