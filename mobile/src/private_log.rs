//! Best-effort redaction for the app's diagnostic log, before any logger sink.
//! Known sensitive values must also be omitted at the call site.

const FIELDS: &[&str] = &[
    "authorization",
    "cookie",
    "set-cookie",
    "access_token",
    "accesstoken",
    "refresh_token",
    "refreshtoken",
    "id_token",
    "idtoken",
    "auth_token",
    "session_token",
    "client_secret",
    "clientsecret",
    "api_key",
    "apikey",
    "api-key",
    "password",
    "token",
    "secret",
    "email",
    "username",
    "account",
    "display_name",
    "query",
    "search_query",
    "searchquery",
    "track_name",
    "title",
];

const PATHS: &[&str] = &[
    "/Users/",
    "/home/",
    "/data/user/",
    "/data/user_de/",
    "/data/data/",
    "/storage/emulated/",
    "/sdcard/",
    "/var/mobile/",
    "/private/var/mobile/",
    "/private/var/folders/",
    "/var/folders/",
    "/Volumes/",
    "/mnt/media_rw/",
    "/tmp/",
    "/private/tmp/",
];

/// Do not attempt to parse arbitrary secret values or filenames. For sensitive
/// assignments and bare local paths, omit the rest of that diagnostic record.
pub fn redact(message: &str, home: &str, data: &str) -> String {
    let lower = message.to_ascii_lowercase();
    let mut sensitive = lower.find("bearer ").map(|at| at + "bearer ".len());
    for field in FIELDS {
        for (at, _) in lower.match_indices(field) {
            if at > 0
                && lower
                    .as_bytes()
                    .get(at - 1)
                    .is_some_and(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
            {
                continue;
            }
            let end = at + field.len();
            let rest = lower[end..].trim_start_matches(['"', '\'']).trim_start();
            if rest.starts_with([':', '=']) {
                let stop = message.len() - rest.len() + 1;
                sensitive = Some(sensitive.map_or(stop, |previous| previous.min(stop)));
            }
        }
    }

    let mut line = match sensitive {
        Some(at) => format!("{} [redacted]", &message[..at]),
        None => message.to_owned(),
    };

    // The actual data/home roots may contain user-chosen names; common device
    // paths cover the OS file picker's external storage locations as well.
    if let Some(at) = PATHS
        .iter()
        .copied()
        .chain([home, data])
        .filter(|path| path.len() > 1)
        .filter_map(|path| line.find(path))
        .min()
    {
        line.truncate(at);
        line.push_str("[local path]");
    }

    let mut clean = String::with_capacity(line.len());
    for part in line.split_inclusive(char::is_whitespace) {
        let token = part.trim_end_matches(char::is_whitespace);
        let lower = token.to_ascii_lowercase();
        let uri = ["https://", "http://", "file://", "content://"]
            .iter()
            .filter_map(|scheme| lower.find(scheme))
            .min();
        let candidate = token.trim_matches(|ch: char| {
            !ch.is_ascii_alphanumeric() && ch != '.' && ch != '-' && ch != '_'
        });
        if let Some(at) = uri {
            clean.push_str(&token[..at]);
            clean.push_str("[url redacted]");
        } else if token.contains('@')
            || candidate.starts_with("ya29.")
            || (candidate.starts_with("eyJ") && candidate.matches('.').count() >= 2)
        {
            clean.push_str("[redacted]");
        } else {
            clean.push_str(token);
        }
        clean.push_str(&part[token.len()..]);
    }
    clean
}

#[cfg(test)]
mod tests {
    use super::redact;

    #[test]
    fn removes_network_addresses_without_losing_the_error_category() {
        assert_eq!(
            redact(
                "lrclib: timed out for url (https://example.invalid/a?track=Private%20song#fragment)",
                "",
                ""
            ),
            "lrclib: timed out for url ([url redacted]"
        );
        assert_eq!(
            redact("open HTTPS://user:pass@example.invalid/path", "", ""),
            "open [url redacted]"
        );
        assert_eq!(
            redact("import content://example.invalid/private", "", ""),
            "import [url redacted]"
        );
    }

    #[test]
    fn removes_whole_paths_including_filenames_with_spaces() {
        for path in [
            "/data/user/0/dev.example/files/Private song.opus",
            "/storage/emulated/0/Music/Private song.opus",
            "/private/var/mobile/Containers/Data/Application/123/Private song.opus",
            "/Users/Example Person/Music/Private song.opus",
            "/custom/profile/Private song.opus",
        ] {
            assert_eq!(
                redact(
                    &format!("couldn't import {path}"),
                    "/ignored",
                    "/custom/profile"
                ),
                "couldn't import [local path]"
            );
        }
        assert_eq!(redact("buffer 1/2", "/", ""), "buffer 1/2");
    }

    #[test]
    fn drops_credentials_accounts_and_search_fields() {
        for line in [
            "Google: Authorization: Bearer synthetic-secret",
            r#"Google: "refresh_token": "synthetic-secret""#,
            "Google: accessToken=synthetic-secret",
            "Google: token = synthetic-secret",
            "Google: password: synthetic-secret",
            "Google: account=synthetic-secret",
            "Google: title: synthetic-secret",
            "Google: query = synthetic-secret words",
            "Google: searchQuery: synthetic-secret",
            "Google: synthetic-secret@example.invalid",
            "Google: eyJsynthetic-secret.payload.signature",
            "Google: ya29.synthetic-secret",
        ] {
            let cleaned = redact(line, "", "");
            assert!(cleaned.starts_with("Google:"), "{cleaned}");
            assert!(!cleaned.contains("synthetic-secret"), "{cleaned}");
        }
    }

    #[test]
    fn preserves_normal_diagnostic_categories() {
        assert_eq!(
            redact(
                "audio: device not responding (code 5)\ncache: retry 2",
                "",
                ""
            ),
            "audio: device not responding (code 5)\ncache: retry 2"
        );
        assert_eq!(
            redact("listenbrainz: token no longer valid; disconnecting", "", ""),
            "listenbrainz: token no longer valid; disconnecting"
        );
    }
}
