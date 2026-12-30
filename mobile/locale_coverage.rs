//! Build-time coverage of bundled Fluent message IDs (not a translation-quality score).
use std::collections::HashSet;

pub fn ids(text: &str) -> HashSet<String> {
    text.lines().filter_map(|line| {
        let (id, _) = line.split_once('=')?;
        let id = id.trim_end();
        if id.starts_with(|c: char| c.is_ascii_alphabetic())
            && id.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-')
        {
            Some(id.to_owned())
        } else { None }
    }).collect()
}
pub fn percent(english: &HashSet<String>, translated: &HashSet<String>) -> u8 {
    if english.is_empty() { return 0; }
    (100 * english.intersection(translated).count() / english.len()) as u8
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn counts_actual_unique_source_ids_and_not_continuations_or_terms() {
        let english = ids("a = A\nb =\n    B\n# note = comment\n    .tooltip = X\n-term = X\nc= C");
        assert_eq!(english.len(), 3);
        let mut translated = ids("a = X\nextra = Other\n    b = continuation");
        translated.extend(ids("a = X again\nb = Y"));
        assert_eq!(percent(&english, &translated), 66);
        translated.extend(ids("c = Z"));
        assert_eq!(percent(&english, &translated), 100);
        assert_eq!(percent(&english, &HashSet::new()), 0);
    }
}
