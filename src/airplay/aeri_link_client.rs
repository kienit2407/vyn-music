//! Session-only Aeri 0.5.2 phone client. No discovery, saved secrets,
//! music retrieval, shared sources, history, or automatic playback.
use super::{
    Cipher,
    aeri_link_wire::{PhoneSrp, half, session_cipher},
};
use base64::{Engine, engine::general_purpose::STANDARD as B64};
use serde_json::{Value, json};
use std::{
    net::{IpAddr, SocketAddr},
    time::Duration,
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpStream,
    time::{Instant, timeout, timeout_at},
};

const SMALL: usize = 4096;
const MAX: usize = 1024 * 1024;
const WAIT: Duration = Duration::from_secs(10);
const PREAMBLE: &[u8; 5] = b"AERI\x01";
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum LinkError {
    Address,
    Code,
    Random,
    Timeout,
    Transport,
    Protocol,
    Authentication,
    Refused,
}
type Result<T> = std::result::Result<T, LinkError>;

/// Explicit address only; never DNS, public addresses, broadcast, or link-local metadata IP.
fn private_address(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v) => v.is_private() && v.octets()[3] != 255,
        IpAddr::V6(v) => v.is_unique_local(),
    }
}
fn random<const N: usize>() -> Result<[u8; N]> {
    let mut r = [0; N];
    getrandom::fill(&mut r).map_err(|_| LinkError::Random)?;
    Ok(r)
}
fn id() -> Result<String> {
    Ok(random::<8>()?.iter().map(|b| format!("{b:02x}")).collect())
}
fn valid_id(id: &str) -> bool {
    id.len() == 16
        && id
            .bytes()
            .all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
}
fn field(v: &Value, name: &str, min: usize, max: usize) -> Result<Vec<u8>> {
    let s = v[name].as_str().ok_or(LinkError::Protocol)?;
    if s.len() > max.div_ceil(3) * 4 {
        return Err(LinkError::Protocol);
    }
    let b = B64.decode(s).map_err(|_| LinkError::Protocol)?;
    if !(min..=max).contains(&b.len()) {
        return Err(LinkError::Protocol);
    }
    Ok(b)
}
fn frame(v: &Value, cap: usize) -> Result<Vec<u8>> {
    let b = serde_json::to_vec(v).map_err(|_| LinkError::Protocol)?;
    if b.is_empty() || b.len() > cap {
        return Err(LinkError::Protocol);
    }
    Ok([&(b.len() as u32).to_be_bytes()[..], &b].concat())
}
fn object(b: &[u8]) -> Result<Value> {
    let v: Value = serde_json::from_slice(b).map_err(|_| LinkError::Protocol)?;
    if !v.is_object() {
        return Err(LinkError::Protocol);
    }
    Ok(v)
}
async fn dial(addr: SocketAddr, deadline: Instant) -> Result<TcpStream> {
    let mut s = timeout_at(deadline, TcpStream::connect(addr))
        .await
        .map_err(|_| LinkError::Timeout)?
        .map_err(|_| LinkError::Transport)?;
    write(&mut s, PREAMBLE, deadline).await?;
    let mut pre = [0; 5];
    read(&mut s, &mut pre, deadline).await?;
    if &pre != PREAMBLE {
        return Err(LinkError::Protocol);
    }
    Ok(s)
}
async fn read(s: &mut TcpStream, b: &mut [u8], d: Instant) -> Result<()> {
    timeout_at(d, s.read_exact(b))
        .await
        .map_err(|_| LinkError::Timeout)?
        .map_err(|_| LinkError::Transport)?;
    Ok(())
}
async fn write(s: &mut TcpStream, b: &[u8], d: Instant) -> Result<()> {
    timeout_at(d, s.write_all(b))
        .await
        .map_err(|_| LinkError::Timeout)?
        .map_err(|_| LinkError::Transport)?;
    Ok(())
}
async fn plain(s: &mut TcpStream, d: Instant) -> Result<Value> {
    let mut len = [0; 4];
    read(s, &mut len, d).await?;
    let len = u32::from_be_bytes(len) as usize;
    if len == 0 || len > SMALL {
        return Err(LinkError::Protocol);
    }
    let mut b = vec![0; len];
    read(s, &mut b, d).await?;
    object(&b)
}
fn kind(v: &Value, t: &str) -> Result<()> {
    if v["t"] == "no" {
        return Err(LinkError::Refused);
    }
    if v["t"] != t {
        return Err(LinkError::Protocol);
    }
    Ok(())
}
struct Key([u8; 32]);
struct Peer {
    desktop: String,
    phone: String,
    key: Key,
}
impl Drop for Key {
    fn drop(&mut self) {
        self.0.fill(0);
        std::hint::black_box(&mut self.0);
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Status {
    pub(crate) playing: bool,
    pub(crate) loading: bool,
    pub(crate) position_ms: u64,
    pub(crate) duration_ms: u64,
    pub(crate) volume_pct: Option<u8>,
    pub(crate) command_ack: u64,
}
pub(crate) enum Event {
    Status(Status),
    Paused,
    Rejected,
    Ping,
    Ignored,
}
/// A connected, authenticated desktop. Drop closes the session; re-pair is required.
/// Caller must cancel/drop this task when the user leaves Link.
pub(crate) struct Client {
    stream: TcpStream,
    cipher: Cipher,
    plain: Vec<u8>,
    seq: u64,
    pending: Option<u64>,
    status: Status,
    last_sent: Instant,
    peer: Peer,
}
impl Client {
    /// Caller must provide explicit user consent; address/port and six-digit code entered by user.
    /// Test-only loopback uses the internal constructor; public path refuses loopback.
    pub(crate) async fn pair(addr: SocketAddr, code: &str) -> Result<Self> {
        if !private_address(addr.ip()) || addr.port() == 0 {
            return Err(LinkError::Address);
        }
        Self::pair_at(addr, code).await
    }
    async fn pair_at(addr: SocketAddr, code: &str) -> Result<Self> {
        if code.len() != 6 || !code.bytes().all(|c| c.is_ascii_digit()) {
            return Err(LinkError::Code);
        }
        let phone = id()?;
        let salt = random::<16>()?;
        let secret = Key(random()?);
        let srp = PhoneSrp::new(code, salt, &secret.0).ok_or(LinkError::Code)?;
        drop(secret);
        let d = Instant::now() + WAIT;
        let mut s = dial(addr, d).await?;
        write(&mut s,&frame(&json!({"t":"pair","v":1,"id":phone,"name":"Vyn","salt":B64.encode(salt),"B":B64.encode(&srp.b_pub)}),SMALL)?,d).await?;
        let said = plain(&mut s, d).await?;
        kind(&said, "pair")?;
        if said["v"] != 1 {
            return Err(LinkError::Protocol);
        }
        let desktop = said["id"]
            .as_str()
            .filter(|x| valid_id(x))
            .ok_or(LinkError::Protocol)?
            .to_owned();
        let (m2, key) = srp
            .finish(
                &field(&said, "A", 1, 384)?,
                &field(&said, "M1", 64, 64)?,
                &phone,
                &desktop,
            )
            .ok_or(LinkError::Authentication)?;
        let key = Key(key);
        write(
            &mut s,
            &frame(&json!({"t":"pair","M2":B64.encode(m2)}), SMALL)?,
            d,
        )
        .await?;
        let said = plain(&mut s, d).await?;
        kind(&said, "pair")?;
        if said["ok"] != true {
            return Err(LinkError::Authentication);
        }
        drop(s);
        Self::open_at(
            addr,
            Peer {
                desktop,
                phone,
                key,
            },
        )
        .await
    }
    /// Load only via an explicit user reconnect; never use the address as identity.
    pub(crate) async fn reconnect(
        addr: SocketAddr,
        desktop: &str,
        load: impl FnOnce(&str) -> Option<([u8; 32], String)>,
    ) -> Result<Self> {
        if !private_address(addr.ip()) || addr.port() == 0 {
            return Err(LinkError::Address);
        }
        if !valid_id(desktop) {
            return Err(LinkError::Authentication);
        }
        let (key, phone) = load(desktop).ok_or(LinkError::Authentication)?;
        let key = Key(key);
        if !valid_id(&phone) {
            return Err(LinkError::Authentication);
        }
        Self::open_at(
            addr,
            Peer {
                desktop: desktop.to_owned(),
                phone,
                key,
            },
        )
        .await
    }
    /// Only an already authenticated client can offer its peer to the secure vault.
    pub(crate) fn remember(
        &self,
        save: impl FnOnce(&str, &str, &[u8; 32]) -> bool,
    ) -> Option<String> {
        save(&self.peer.desktop, &self.peer.phone, &self.peer.key.0)
            .then(|| self.peer.desktop.clone())
    }
    async fn open_at(addr: SocketAddr, peer: Peer) -> Result<Self> {
        let d = Instant::now() + WAIT;
        let mut s = dial(addr, d).await?;
        let r = Key(random()?);
        let nonce = random::<32>()?;
        write(&mut s,&frame(&json!({"t":"open","v":1,"id":peer.phone,"n":B64.encode(nonce),"e":B64.encode(half(&r.0))}),SMALL)?,d).await?;
        let said = plain(&mut s, d).await?;
        kind(&said, "open")?;
        if said["v"] != 1 || said["id"] != peer.desktop {
            return Err(LinkError::Authentication);
        }
        let dn: [u8; 32] = field(&said, "n", 32, 32)?
            .try_into()
            .map_err(|_| LinkError::Protocol)?;
        let cipher = session_cipher(
            &peer.key.0,
            &r.0,
            &nonce,
            &dn,
            &field(&said, "e", 384, 384)?,
        )
        .ok_or(LinkError::Authentication)?;
        drop(r);
        let mut client = Self {
            stream: s,
            cipher,
            plain: Vec::new(),
            seq: 0,
            pending: None,
            status: Status::default(),
            last_sent: Instant::now(),
            peer,
        };
        let hello = client.hear(d).await?;
        if hello["t"] != "hello"
            || hello["app"] != "desktop"
            || !hello["caps"]
                .as_array()
                .is_some_and(|c| c.iter().any(|v| v == "remote"))
        {
            return Err(LinkError::Protocol);
        }
        // Never request reciprocal control, handoff, or data synchronization.
        client.say(&json!({"t":"hello","app":"phone","ver":"1.0","name":"Vyn","now":0,"caps":["remote"]}),d).await?;
        Ok(client)
    }
    async fn say(&mut self, v: &Value, d: Instant) -> Result<()> {
        let sealed = self.cipher.seal(&frame(v, SMALL)?);
        write(&mut self.stream, &sealed, d).await?;
        self.last_sent = Instant::now();
        Ok(())
    }
    async fn hear(&mut self, d: Instant) -> Result<Value> {
        loop {
            if self.plain.len() >= 4 {
                let len = u32::from_be_bytes(self.plain[..4].try_into().unwrap()) as usize;
                if len == 0 || len > MAX {
                    return Err(LinkError::Protocol);
                }
                if self.plain.len() >= len + 4 {
                    let v = object(&self.plain[4..4 + len])?;
                    self.plain.drain(..4 + len);
                    return Ok(v);
                }
            }
            let mut len = [0; 2];
            read(&mut self.stream, &mut len, d).await?;
            let n = u16::from_le_bytes(len) as usize;
            if n == 0 || n > 1024 || self.plain.len() > MAX + 1024 {
                return Err(LinkError::Protocol);
            }
            let mut block = vec![0; 2 + n + 16];
            block[..2].copy_from_slice(&len);
            read(&mut self.stream, &mut block[2..], d).await?;
            self.cipher
                .open(&mut block, &mut self.plain)
                .map_err(|_| LinkError::Authentication)?;
        }
    }
    /// Commands never start or fetch music; volume and pause act on existing playback.
    pub(crate) async fn pause(&mut self) -> Result<()> {
        if self.pending.is_some() || !self.status.playing {
            return Err(LinkError::Refused);
        }
        self.seq = self.seq.checked_add(1).ok_or(LinkError::Protocol)?;
        self.say(
            &json!({"t":"cmd","n":self.seq,"k":"pause"}),
            Instant::now() + WAIT,
        )
        .await?;
        self.pending = Some(self.seq);
        Ok(())
    }
    /// Explicit volume adjustment of the already playing desktop; no fetch or play.
    pub(crate) async fn volume(&mut self, pct: u8) -> Result<()> {
        if pct > 100
            || self.pending.is_some()
            || !self.status.playing
            || self.status.volume_pct.is_none()
        {
            return Err(LinkError::Refused);
        }
        self.seq = self.seq.checked_add(1).ok_or(LinkError::Protocol)?;
        self.say(
            &json!({"t":"cmd","n":self.seq,"k":"volume","value":f64::from(pct)/100.0}),
            Instant::now() + WAIT,
        )
        .await?;
        self.pending = Some(self.seq);
        Ok(())
    }
    /// Must be called while connected; on any error caller must drop the whole client.
    pub(crate) async fn next(&mut self) -> Result<Event> {
        let v = self.hear(Instant::now() + Duration::from_secs(30)).await?;
        if self.last_sent.elapsed() >= Duration::from_secs(10) {
            self.say(&json!({"t":"ping"}), Instant::now() + WAIT)
                .await?;
        }
        // Ignore track/queue/title/URLs and all other data; never transfer to the player.
        match v["t"].as_str() {
            Some("state") => {
                let max = 7 * 24 * 60 * 60 * 1000;
                let playing = v["playing"].as_bool().ok_or(LinkError::Protocol)?;
                self.status = Status {
                    playing,
                    loading: v["loading"].as_bool().unwrap_or(false),
                    position_ms: v["pos"].as_u64().unwrap_or(0).min(max),
                    duration_ms: v["dur"].as_u64().unwrap_or(0).min(max),
                    volume_pct: v["volume"]
                        .as_f64()
                        .filter(|x| x.is_finite() && (0.0..=1.0).contains(x))
                        .map(|x| (x * 100.0).round() as u8),
                    command_ack: self.status.command_ack,
                };
                if self
                    .pending
                    .is_some_and(|n| v["cmd"].as_u64().is_some_and(|ack| ack >= n))
                {
                    self.status.command_ack = self.pending.take().unwrap();
                }
                Ok(Event::Status(self.status))
            }
            Some("tick") => {
                if let Some(pos) = v["pos"].as_u64() {
                    self.status.position_ms = pos.min(7 * 24 * 60 * 60 * 1000)
                }
                Ok(Event::Status(self.status))
            }
            Some("ok" | "no") if self.pending.is_some_and(|n| v["n"].as_u64() == Some(n)) => {
                self.status.command_ack = self.pending.take().unwrap();
                Ok(if v["t"] == "ok" {
                    Event::Status(self.status)
                } else {
                    Event::Rejected
                })
            }
            Some("ping") => {
                self.say(&json!({"t":"ping"}), Instant::now() + WAIT)
                    .await?;
                Ok(Event::Ping)
            }
            _ => Ok(Event::Ignored),
        }
    }
    pub(crate) async fn disconnect(mut self) {
        let _ = timeout(Duration::from_secs(1), self.stream.shutdown()).await;
    }
}

#[cfg(test)]
mod tests {
    use super::super::{Proofs, derive, group, h, pad};
    use super::*;
    use num_bigint::BigUint;
    use tokio::net::TcpListener;

    // Exact upstream host SRP client, used only as the mock peer.
    fn desktop_srp(
        user: &[u8],
        pin: &[u8],
        salt: &[u8],
        b_pub: &[u8],
        secret: &[u8],
    ) -> Option<Proofs> {
        let (n, g) = group();
        let len = n.to_bytes_be().len();
        let b = BigUint::from_bytes_be(b_pub);
        if (&b % n) == BigUint::ZERO {
            return None;
        }
        let a = BigUint::from_bytes_be(secret);
        let a_pub = g.modpow(&a, n);
        let k = BigUint::from_bytes_be(&h(&[&n.to_bytes_be(), &pad(g, len)]));
        let u = BigUint::from_bytes_be(&h(&[&pad(&a_pub, len), &pad(&b, len)]));
        if u == BigUint::ZERO {
            return None;
        }
        let x = BigUint::from_bytes_be(&h(&[salt, &h(&[user, b":", pin])]));
        // S = (B - k·g^x)^(a + u·x), kept positive mod N.
        let kgx = (k * g.modpow(&x, n)) % n;
        let base = ((&b % n) + n - kgx) % n;
        let s = base.modpow(&(&a + &u * &x), n);
        let key = h(&[&s.to_bytes_be()]);
        let hn = h(&[&n.to_bytes_be()]);
        let hg = h(&[&g.to_bytes_be()]);
        let hn_xor_hg: Vec<u8> = hn.iter().zip(&hg).map(|(a, b)| a ^ b).collect();
        let a_bytes = a_pub.to_bytes_be();
        let m1 = h(&[
            &hn_xor_hg,
            &h(&[user]),
            salt,
            &a_bytes,
            &b.to_bytes_be(),
            &key,
        ]);
        let m2 = h(&[&a_bytes, &m1, &key]);
        Some(Proofs {
            a_pub: a_bytes,
            m1,
            m2,
            key,
        })
    }
    async fn accept(l: &TcpListener) -> TcpStream {
        let (mut s, _) = l.accept().await.unwrap();
        let mut pre = [0; 5];
        s.read_exact(&mut pre).await.unwrap();
        assert_eq!(&pre, PREAMBLE);
        s.write_all(PREAMBLE).await.unwrap();
        s
    }
    async fn reply(s: &mut TcpStream, v: Value) {
        s.write_all(&frame(&v, SMALL).unwrap()).await.unwrap();
    }
    async fn secure_send(s: &mut TcpStream, c: &mut Cipher, v: Value) {
        s.write_all(&c.seal(&frame(&v, SMALL).unwrap()))
            .await
            .unwrap();
    }
    async fn secure_hear(s: &mut TcpStream, c: &mut Cipher) -> Value {
        let mut len = [0; 2];
        s.read_exact(&mut len).await.unwrap();
        let n = u16::from_le_bytes(len) as usize;
        let mut b = vec![0; n + 18];
        b[..2].copy_from_slice(&len);
        s.read_exact(&mut b[2..]).await.unwrap();
        let mut plain = Vec::new();
        c.open(&mut b, &mut plain).unwrap();
        object(&plain[4..]).unwrap()
    }
    #[tokio::test]
    async fn exact_phone_pair_open_status_pause() {
        let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = l.local_addr().unwrap();
        let host = tokio::spawn(async move {
            let d = Instant::now() + WAIT;
            let mut s = accept(&l).await;
            let pair = plain(&mut s, d).await.unwrap();
            let phone = pair["id"].as_str().unwrap();
            let desk = "8899aabbccddeeff";
            let proof = desktop_srp(
                b"aeri-link",
                b"123456",
                &field(&pair, "salt", 16, 16).unwrap(),
                &field(&pair, "B", 1, 384).unwrap(),
                &[0x11; 32],
            )
            .unwrap();
            reply(&mut s,json!({"t":"pair","v":1,"id":desk,"A":B64.encode(&proof.a_pub),"M1":B64.encode(&proof.m1)})).await;
            let m2 = plain(&mut s, d).await.unwrap();
            assert_eq!(field(&m2, "M2", 64, 64).unwrap(), proof.m2);
            let key = derive(
                &proof.key,
                format!("{phone}{desk}").as_bytes(),
                b"aeri-link pair",
            );
            reply(&mut s, json!({"t":"pair","ok":true})).await;
            drop(s);
            let mut s = accept(&l).await;
            let open = plain(&mut s, d).await.unwrap();
            assert_eq!(open["id"], phone);
            let phone_e = field(&open, "e", 384, 384).unwrap();
            let phone_n = field(&open, "n", 32, 32).unwrap();
            let desk_n = [0x44; 32];
            let r = [0x66; 32];
            let desk_e = half(&r);
            let (n, _) = group();
            let dh = pad(
                &BigUint::from_bytes_be(&phone_e).modpow(&BigUint::from_bytes_be(&r), n),
                384,
            );
            let ikm = [&key[..], &dh].concat();
            let salt = [&phone_n[..], &desk_n].concat();
            let keys = |way: &[u8]| derive(&ikm, &salt, &[way, &phone_e, &desk_e].concat());
            let mut cipher = Cipher::with(keys(b"aeri-link d2p"), keys(b"aeri-link p2d"));
            reply(
                &mut s,
                json!({"t":"open","v":1,"id":desk,"n":B64.encode(desk_n),"e":B64.encode(desk_e)}),
            )
            .await;
            secure_send(&mut s,&mut cipher,json!({"t":"hello","app":"desktop","caps":["remote","play","control","sources","plays"]})).await;
            let hello = secure_hear(&mut s, &mut cipher).await;
            assert_eq!(hello["caps"], json!(["remote"]));
            secure_send(
                &mut s,
                &mut cipher,
                json!({"t":"state","playing":true,"pos":100,"dur":2000,"volume":0.5,"track":{"url":"ignored"}}),
            )
            .await;
            let volume = secure_hear(&mut s, &mut cipher).await;
            assert_eq!(volume, json!({"t":"cmd","n":1,"k":"volume","value":0.6}));
            secure_send(
                &mut s,
                &mut cipher,
                json!({"t":"state","playing":true,"cmd":1,"pos":120,"dur":2000,"volume":0.6}),
            )
            .await;
            let p = secure_hear(&mut s, &mut cipher).await;
            assert_eq!(p, json!({"t":"cmd","n":2,"k":"pause"}));
            secure_send(
                &mut s,
                &mut cipher,
                json!({"t":"state","playing":false,"cmd":2,"pos":140,"dur":2000,"volume":0.6}),
            )
            .await;
        });
        let mut client = Client::pair_at(addr, "123456").await.unwrap();
        assert!(matches!(
            client.next().await.unwrap(),
            Event::Status(Status { playing: true, .. })
        ));
        assert!(matches!(client.volume(101).await, Err(LinkError::Refused)));
        client.volume(60).await.unwrap();
        assert!(matches!(client.volume(70).await, Err(LinkError::Refused)));
        assert!(matches!(
            client.next().await.unwrap(),
            Event::Status(Status {
                volume_pct: Some(60),
                command_ack: 1,
                ..
            })
        ));
        client.pause().await.unwrap();
        assert!(matches!(
            client.next().await.unwrap(),
            Event::Status(Status { playing: false, .. })
        ));
        client.disconnect().await;
        host.await.unwrap();
    }
    #[tokio::test]
    async fn rejects_unapproved_addresses_before_network() {
        for addr in [
            "127.0.0.1:26541",
            "8.8.8.8:26541",
            "169.254.169.254:26541",
            "192.168.0.255:26541",
        ] {
            assert!(matches!(
                Client::pair(addr.parse().unwrap(), "123456").await,
                Err(LinkError::Address)
            ));
        }
    }
    #[tokio::test]
    async fn remembered_peer_reconnect_authenticates_saved_identity() {
        let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = l.local_addr().unwrap();
        let desktop = "8899aabbccddeeff";
        let phone = "0011223344556677";
        let key = [0x66; 32];
        let host = tokio::spawn(async move {
            let mut replay = Vec::new();
            for pass in 0..3 {
                let mut s = accept(&l).await;
                let open = plain(&mut s, Instant::now() + WAIT).await.unwrap();
                assert_eq!(open["id"], phone);
                let phone_e = field(&open, "e", 384, 384).unwrap();
                let phone_n = field(&open, "n", 32, 32).unwrap();
                let desk_n = [0x44; 32];
                let r = [0x66; 32];
                let desk_e = half(&r);
                let (n, _) = group();
                let dh = pad(
                    &BigUint::from_bytes_be(&phone_e).modpow(&BigUint::from_bytes_be(&r), n),
                    384,
                );
                let ikm = [&key[..], &dh].concat();
                let salt = [&phone_n[..], &desk_n].concat();
                let keys = |way: &[u8]| derive(&ikm, &salt, &[way, &phone_e, &desk_e].concat());
                let mut cipher = Cipher::with(keys(b"aeri-link d2p"), keys(b"aeri-link p2d"));
                reply(&mut s,json!({"t":"open","v":1,"id":if pass==2{"ffffffffffffffff"}else{desktop},"n":B64.encode(desk_n),"e":B64.encode(desk_e)})).await;
                if pass == 2 {
                    continue;
                }
                if pass == 1 {
                    s.write_all(&replay).await.unwrap();
                    continue;
                }
                replay = cipher.seal(
                    &frame(
                        &json!({"t":"hello","app":"desktop","caps":["remote"]}),
                        SMALL,
                    )
                    .unwrap(),
                );
                s.write_all(&replay).await.unwrap();
                assert_eq!(
                    secure_hear(&mut s, &mut cipher).await["caps"],
                    json!(["remote"])
                );
            }
        });
        let peer = || Peer {
            desktop: desktop.to_owned(),
            phone: phone.to_owned(),
            key: Key(key),
        };
        let client = Client::open_at(addr, peer()).await.unwrap();
        assert_eq!(
            client.remember(|d, p, k| d == desktop && p == phone && k == &key),
            Some(desktop.to_owned())
        );
        assert!(client.remember(|_, _, _| false).is_none());
        client.disconnect().await;
        assert!(matches!(
            Client::open_at(addr, peer()).await,
            Err(LinkError::Authentication)
        ));
        assert!(matches!(
            Client::open_at(addr, peer()).await,
            Err(LinkError::Authentication)
        ));
        host.await.unwrap();
    }
}
