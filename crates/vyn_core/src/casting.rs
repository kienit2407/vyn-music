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
pub const MDNS_FCAST_SERVICE: &str = "_fcast._tcp.local.";
pub const SSDP_MULTICAST_ADDR: &str = "239.255.255.250:1900";
pub const SSDP_AVTRANSPORT_ST: &str = "urn:schemas-upnp-org:service:AVTransport:1";

/// Upstream `#1583`: SSDP M-SEARCH datagram for discovering DLNA TVs & speakers.
pub const SSDP_MSEARCH_AVTRANSPORT: &str = "M-SEARCH * HTTP/1.1\r\n\
HOST: 239.255.255.250:1900\r\n\
MAN: \"ssdp:discover\"\r\n\
MX: 2\r\n\
ST: urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n";

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CastProtocol {
    AirPlay,
    Chromecast,
    Dlna,
    FCast,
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

/// Parses a DLNA SSDP M-SEARCH HTTP response (`#1583`) into a [DiscoveredCastDevice].
pub fn parse_dlna_ssdp_response(response: &str) -> Option<DiscoveredCastDevice> {
    let mut location: Option<String> = None;
    let mut usn: Option<String> = None;
    let mut server: Option<String> = None;
    for line in response.lines() {
        if let Some((k, v)) = line.split_once(':') {
            match k.trim().to_ascii_lowercase().as_str() {
                "location" => location = Some(v.trim().to_owned()),
                "usn" => usn = Some(v.trim().to_owned()),
                "server" => server = Some(v.trim().to_owned()),
                _ => {}
            }
        }
    }
    let loc = location?;
    let without_scheme = loc
        .strip_prefix("http://")
        .or_else(|| loc.strip_prefix("https://"))?;
    let authority = without_scheme.split('/').next()?;
    let (host, port) = match authority.split_once(':') {
        Some((h, p)) => (h.trim(), p.trim().parse::<u16>().ok()?),
        None => (authority.trim(), 80),
    };
    if host.is_empty() || port == 0 {
        return None;
    }
    let id_core = usn
        .as_deref()
        .and_then(|u| u.split("::").next())
        .unwrap_or(authority)
        .trim();
    let display = server
        .as_deref()
        .filter(|s| !s.is_empty())
        .unwrap_or(host)
        .to_owned();
    Some(DiscoveredCastDevice {
        id: format!("dlna:{id_core}"),
        name: display,
        host: host.to_owned(),
        port,
        protocol: CastProtocol::Dlna,
        model: server,
    })
}

fn xml_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(ch),
        }
    }
    out
}

/// Builds a DLNA UPnP `AVTransport:1#SetAVTransportURI` SOAP envelope (`#1583`).
pub fn build_dlna_set_uri_soap(stream_url: &str, title: &str, artist: &str) -> String {
    let didl = format!(
        "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" \
xmlns:dc=\"http://purl.org/dc/elements/1.1/\" \
xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">\
<item id=\"0\" parentID=\"-1\" restricted=\"1\">\
<dc:title>{}</dc:title><upnp:artist>{}</upnp:artist>\
<upnp:class>object.item.audioItem.musicTrack</upnp:class>\
<res protocolInfo=\"http-get:*:audio/mpeg:*\">{}</res></item></DIDL-Lite>",
        xml_escape(title),
        xml_escape(artist),
        xml_escape(stream_url),
    );
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>\
<u:SetAVTransportURI xmlns:u=\"{SSDP_AVTRANSPORT_ST}\">\
<InstanceID>0</InstanceID><CurrentURI>{}</CurrentURI>\
<CurrentURIMetaData>{}</CurrentURIMetaData>\
</u:SetAVTransportURI></s:Body></s:Envelope>",
        xml_escape(stream_url),
        xml_escape(&didl),
    )
}

/// Builds a DLNA `AVTransport:1#Play` SOAP envelope (`#1583`).
pub fn build_dlna_play_soap() -> String {
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>\
<u:Play xmlns:u=\"{SSDP_AVTRANSPORT_ST}\"><InstanceID>0</InstanceID><Speed>1</Speed></u:Play>\
</s:Body></s:Envelope>"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_dlna_ssdp_and_builds_avtransport_soap_1583() {
        let ssdp = "HTTP/1.1 200 OK\r\n\
LOCATION: http://192.168.1.77:9197/dmr\r\n\
USN: uuid:tv-living-room-01::urn:schemas-upnp-org:service:AVTransport:1\r\n\
SERVER: Samsung Smart TV/1.0 UPnP/1.1\r\n\r\n";
        let dev = parse_dlna_ssdp_response(ssdp).unwrap();
        assert_eq!(dev.protocol, CastProtocol::Dlna);
        assert_eq!(dev.id, "dlna:uuid:tv-living-room-01");
        assert_eq!(dev.host, "192.168.1.77");
        assert_eq!(dev.port, 9197);

        let soap = build_dlna_set_uri_soap(
            "http://192.168.1.10:8080/stream?a=1&b=2",
            "Night & Day",
            "Vyn <Band>",
        );
        assert!(soap.contains("SetAVTransportURI"));
        assert!(soap.contains("&amp;b=2"));
        assert!(soap.contains("Vyn &amp;lt;Band&amp;gt;"));
        assert!(build_dlna_play_soap().contains("<u:Play"));
    }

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
