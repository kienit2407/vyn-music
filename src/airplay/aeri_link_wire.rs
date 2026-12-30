//! Aeri Link 0.5.2 phone-role wire primitives, isolated from transport and UI.
//! Adapted from Aeri fefcf5b src/aerilink.rs and src/aerilink/tests.rs (GPL-3.0).
//! Not a pairing service: no sockets, discovery, storage, messages or capabilities are exposed.
//! Production wiring requires credential storage and verified host interoperability.
use super::{Cipher, derive, group, h, pad};
use num_bigint::BigUint;

// Upstream SRP uses the phone as the server, even though it dials the desktop.
const USER: &[u8] = b"aeri-link";

fn equal_proof(a: &[u8], b: &[u8]) -> bool {
    // Follow upstream's fixed-length hashed proof comparison.
    if a.len() != 64 || b.len() != 64 {
        return false;
    }
    let (a, b) = (h(&[a]), h(&[b]));
    std::hint::black_box(a.iter().zip(&b).fold(0, |d, (x, y)| d | (x ^ y))) == 0
}

pub(super) struct PhoneSrp {
    salt: [u8; 16],
    b: BigUint,
    v: BigUint,
    pub(super) b_pub: Vec<u8>,
}
impl PhoneSrp {
    pub(super) fn new(code: &str, salt: [u8; 16], secret: &[u8; 32]) -> Option<Self> {
        if code.len() != 6
            || !code.bytes().all(|c| c.is_ascii_digit())
            || secret.iter().all(|&b| b == 0)
        {
            return None;
        }
        let (n, g) = group();
        let x = BigUint::from_bytes_be(&h(&[&salt, &h(&[USER, b":", code.as_bytes()])]));
        let v = g.modpow(&x, n);
        let k = BigUint::from_bytes_be(&h(&[&n.to_bytes_be(), &pad(g, 384)]));
        let b = BigUint::from_bytes_be(secret);
        let b_pub = ((k * &v + g.modpow(&b, n)) % n).to_bytes_be();
        Some(Self { salt, b, v, b_pub })
    }

    // Consume one challenge even if the proof is wrong; no key before verification.
    pub(super) fn finish(
        self,
        a_pub: &[u8],
        m1: &[u8],
        phone: &str,
        desktop: &str,
    ) -> Option<(Vec<u8>, [u8; 32])> {
        let valid_id = |id: &str| {
            id.len() == 16
                && id
                    .bytes()
                    .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
        };
        if !valid_id(phone) || !valid_id(desktop) || a_pub.is_empty() || a_pub.len() > 384 {
            return None;
        }
        let (n, g) = group();
        let a = BigUint::from_bytes_be(a_pub);
        if a == BigUint::ZERO || &a >= n || a.to_bytes_be() != a_pub {
            return None;
        }
        let u = BigUint::from_bytes_be(&h(&[
            &pad(&a, 384),
            &pad(&BigUint::from_bytes_be(&self.b_pub), 384),
        ]));
        if u == BigUint::ZERO {
            return None;
        }
        let mut key = h(&[&(a * self.v.modpow(&u, n)).modpow(&self.b, n).to_bytes_be()]);
        let xored: Vec<u8> = h(&[&n.to_bytes_be()])
            .iter()
            .zip(h(&[&g.to_bytes_be()]))
            .map(|(a, b)| a ^ b)
            .collect();
        let expected = h(&[&xored, &h(&[USER]), &self.salt, a_pub, &self.b_pub, &key]);
        let answer = if equal_proof(m1, &expected) {
            let m2 = h(&[a_pub, &expected, &key]);
            Some((
                m2,
                derive(
                    &key,
                    format!("{phone}{desktop}").as_bytes(),
                    b"aeri-link pair",
                ),
            ))
        } else {
            None
        };
        key.fill(0);
        std::hint::black_box(&mut key);
        answer
    }
}

pub(super) fn half(r: &[u8; 32]) -> Vec<u8> {
    let (n, g) = group();
    pad(&g.modpow(&BigUint::from_bytes_be(r), n), 384)
}
fn meet(r: &[u8; 32], theirs: &[u8]) -> Option<Vec<u8>> {
    if theirs.len() != 384 || r.iter().all(|&b| b == 0) {
        return None;
    }
    let (n, _) = group();
    let one = BigUint::from(1u32);
    let e = BigUint::from_bytes_be(theirs);
    if e == BigUint::ZERO || e == one || &e >= n || e == n - &one {
        return None;
    }
    Some(pad(&e.modpow(&BigUint::from_bytes_be(r), n), 384))
}

pub(super) fn session_cipher(
    pair_key: &[u8; 32],
    r: &[u8; 32],
    phone_nonce: &[u8; 32],
    desk_nonce: &[u8; 32],
    desk_e: &[u8],
) -> Option<Cipher> {
    let mut dh = meet(r, desk_e)?;
    let phone_e = half(r);
    let salt = [phone_nonce.as_slice(), desk_nonce].concat();
    let mut ikm = [pair_key.as_slice(), &dh].concat();
    let keys = |way: &[u8]| derive(&ikm, &salt, &[way, &phone_e, desk_e].concat());
    let cipher = Cipher::with(keys(b"aeri-link p2d"), keys(b"aeri-link d2p"));
    ikm.fill(0);
    dh.fill(0);
    std::hint::black_box((&mut ikm, &mut dh));
    Some(cipher)
}

#[cfg(test)]
mod tests {
    use super::*;
    use sha2::{Digest, Sha256};
    fn hex(b: &[u8]) -> String {
        b.iter().map(|b| format!("{b:02x}")).collect()
    }
    fn decode(s: &str) -> Vec<u8> {
        s.as_bytes()
            .chunks_exact(2)
            .map(|p| u8::from_str_radix(std::str::from_utf8(p).unwrap(), 16).unwrap())
            .collect()
    }
    #[test]
    fn aeri_pair_public_vector() {
        let salt = std::array::from_fn(|i| i as u8);
        let phone = PhoneSrp::new("123456", salt, &[0x22; 32]).unwrap();
        assert_eq!(
            hex(&Sha256::digest(&phone.b_pub)),
            "40ac0da8f0a28cc6a3e360fee68f75a55b4ae8fdcf01531c54b3888850edd78d"
        );
        assert!(
            phone
                .finish(&[1], &[0; 64], "0011223344556677", "8899aabbccddeeff")
                .is_none()
        );
        assert!(PhoneSrp::new("abc123", salt, &[0x22; 32]).is_none());
    }
    #[test]
    fn aeri_pair_verifies_both_proofs() {
        let salt = std::array::from_fn(|i| i as u8);
        let a = decode(
            "c95341372ca4d0b469f87c0ae37bda635713223b577ef5e8d64a959a54e5395722fea50e71bbd44306055760924a64885805ae13545fcfc7e65f4e7b75c765a112d267f79bffb8353d96ae81cfa64ca7eb687a5dba4cf223b21e1362489ca3e056254b25f610c00643490ea19944f6d3d0872bdcc5fc338bebc8936f30b695924e117f364a4cfc3898eeaa1a4bb98957df8eb046eba3cf42558138ca616a1dc7991426292dd258693bbd4c11816e3064e4a7c536f7255ae61735db25e3cf0349eb8b3e9848d0aa572b0f809d8983f1b280581aba96104422fcf088b698f8d899115a5653cc473e87f5e45552a5a126c8b7fc273bd2cd12bfb15ff3501a572b17608f16c33f6e971081f3af1be37a0a96748f60d204e935f6a5d2a71303aea434b45bcb9ab6b4444208d3fdf7a00c07a3ba2a09b56b578170c78ba1573ca2692406ba8d461e43bb3d160f0024a388d7234236537e29c3604f666c69d7244eae29a0e8b9fa5ee490890e5892973fa535707fbe8f06e90dcbb99c7b39b5eb2b45fb",
        );
        let m1 = decode(
            "eb4f4e5fee9e7a138610df6520672548a5aee37c293923397d6298ffff5a84a6080efa3a32710f78f4ded6df95a69b65440848ad00ac486c293b47d5d2d8d6e6",
        );
        let phone = PhoneSrp::new("123456", salt, &[0x22; 32]).unwrap();
        let (m2, key) = phone
            .finish(&a, &m1, "0011223344556677", "8899aabbccddeeff")
            .unwrap();
        assert_eq!(
            hex(&m2),
            "77daea6c7a090b32481bdf7a02be37b29d5b0c8419efdff2164d10558c10863b94d054a77dda3f69ffd7d0f9a26afa23f8d18cc39321a4138766ce81c5b5498b"
        );
        assert_eq!(
            hex(&key),
            "65fb1893de20b7f1cbc3d4d89b2bcd0f734ff969eea0aeebba23d8f51037062f"
        );
        let wrong = PhoneSrp::new("654321", salt, &[0x22; 32]).unwrap();
        assert!(
            wrong
                .finish(&a, &m1, "0011223344556677", "8899aabbccddeeff")
                .is_none()
        );
    }
    #[test]
    fn aeri_session_wire_vector() {
        let key: [u8; 32] =
            decode("65fb1893de20b7f1cbc3d4d89b2bcd0f734ff969eea0aeebba23d8f51037062f")
                .try_into()
                .unwrap();
        let desk_e = half(&[0x66; 32]);
        let mut cipher =
            session_cipher(&key, &[0x55; 32], &[0x33; 32], &[0x44; 32], &desk_e).unwrap();
        let ping = b"\x00\x00\x00\x0c{\"t\":\"ping\"}";
        assert_eq!(
            hex(&cipher.seal(ping)),
            "100003e0afdc1310cbc3d601a372c994e6887ce6a49cf6ec0c7311d306b930a90e15"
        );
        let mut raw =
            decode("1000822af3d1730b69232d3143d1b8f49dc0bab9a7486d660211ac9debe74c785730");
        let mut plain = Vec::new();
        cipher.open(&mut raw, &mut plain).unwrap();
        assert_eq!(plain, ping);
        let mut replay =
            decode("1000822af3d1730b69232d3143d1b8f49dc0bab9a7486d660211ac9debe74c785730");
        assert!(cipher.open(&mut replay, &mut Vec::new()).is_err());
        assert!(meet(&[7; 32], &[0; 384]).is_none());
    }
}
