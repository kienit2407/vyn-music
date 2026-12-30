//! A device-only listening recap. Be explicit about what was measured and do
//! not infer minutes from the library's song durations or recency history.
use super::super::mobile_recap::{self, Period, Rank};
#[path = "recap_png.rs"]
mod recap_png;
use super::*;

fn period_label(period: Period) -> &'static str {
    match period {
        Period::Week => crate::tr!("mobile-recap-week"),
        Period::Month => crate::tr!("mobile-recap-month"),
        Period::Year => crate::tr!("mobile-recap-year"),
    }
}

fn time_text(ms: u64) -> String {
    let seconds = ms / 1000;
    if seconds == 0 {
        crate::tr!("mobile-recap-less-second").to_owned()
    } else if seconds < 60 {
        crate::tr!("mobile-recap-seconds", n = seconds)
    } else if seconds < 3600 {
        crate::tr!("mobile-recap-minutes", n = seconds / 60)
    } else {
        crate::tr!(
            "mobile-recap-hours",
            h = seconds / 3600,
            m = (seconds % 3600) / 60
        )
    }
}

fn ranking(ui: &mut Ui, title: &str, rows: &[Rank], color: Color32) {
    ui.add_space(16.0);
    ui.label(RichText::new(title).font(theme::bold(21.0)).color(ink()));
    ui.add_space(6.0);
    if rows.is_empty() {
        widgets::note(
            ui,
            crate::tr!("mobile-recap-no-names"),
            theme::regular(13.0),
            secondary(),
        );
        return;
    }
    let first = rows.first().map_or(1, |row| row.ms.max(1));
    for (index, row) in rows.iter().enumerate() {
        let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 58.0), Sense::hover());
        let n = ui.painter().layout_no_wrap(
            (index + 1).to_string(),
            theme::semibold(14.0),
            secondary(),
        );
        ui.painter().galley(
            rect.left_center() + vec2(4.0, -n.size().y * 0.5),
            n,
            secondary(),
        );
        let time = ui
            .painter()
            .layout_no_wrap(time_text(row.ms), theme::semibold(13.0), ink());
        let end = rect.right() - 2.0;
        let start = rect.left() + 34.0;
        let track_end = (end - time.size().x - 12.0).max(start + 10.0);
        let width = track_end - start;
        let name = if row.title.is_empty() {
            crate::tr!("mobile-recap-unknown")
        } else {
            &row.title
        };
        let g = widgets::galley(ui, name, theme::semibold(15.0), ink(), width);
        ui.painter().galley(pos2(start, rect.top() + 5.0), g, ink());
        if !row.subtitle.is_empty() {
            let subtitle =
                widgets::galley(ui, &row.subtitle, theme::regular(12.0), secondary(), width);
            ui.painter()
                .galley(pos2(start, rect.top() + 25.0), subtitle, secondary());
        }
        ui.painter().galley(
            pos2(end - time.size().x, rect.center().y - time.size().y * 0.5),
            time,
            ink(),
        );
        // A genuine comparison of measured time (not a decorative waveform).
        let rail = Rect::from_min_size(pos2(start, rect.bottom() - 7.0), vec2(width, 3.0));
        ui.painter()
            .rect_filled(rail, 1.5, theme::glass_panel(0.13));
        let fill =
            rail.with_max_x(rail.left() + rail.width() * (row.ms as f32 / first as f32).min(1.0));
        ui.painter().rect_filled(fill, 1.5, color);
    }
}

// Local, silent cards. A story is a presentation of exactly the current
// summary, not a new listen session or an audio player.
struct StoryCard {
    label: &'static str,
    value: String,
    note: String,
}

fn story_cards(summary: &mobile_recap::Summary) -> Vec<StoryCard> {
    let mut cards = vec![StoryCard {
        label: crate::tr!("mobile-recap-heard"),
        value: time_text(summary.total_ms),
        note: crate::tr!("mobile-recap-story-local").to_owned(),
    }];
    if summary.total_ms >= 10_000 {
        for (label, rows) in [
            (crate::tr!("mobile-recap-top-tracks"), &summary.tracks),
            (crate::tr!("mobile-recap-top-artists"), &summary.artists),
        ] {
            if let Some(row) = rows.first() {
                let title = if row.title.is_empty() {
                    crate::tr!("mobile-recap-unknown")
                } else { &row.title };
                cards.push(StoryCard {
                    label, value: title.to_owned(),
                    note: if row.subtitle.is_empty() { time_text(row.ms) }
                        else { format!("{} · {}", row.subtitle, time_text(row.ms)) },
                });
            }
        }
    }
    cards
}

fn short(s: &str, max: usize) -> String {
    use unicode_segmentation::UnicodeSegmentation;
    let mut parts = s.graphemes(true);
    let mut text: String = parts.by_ref().take(max).collect();
    if parts.next().is_some() { text.push('…'); }
    text
}

fn xml_text(s: &str) -> String {
    s.chars().filter(|c| !c.is_control()).fold(String::new(), |mut out, c| {
        match c {
            '&' => out.push_str("&amp;"), '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"), '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"), _ => out.push(c),
        }
        out
    })
}

fn svg_card(card: &StoryCard, period: &str) -> String {
    let text = |s: &str, limit| xml_text(&short(s, limit));
    // No URLs, embedded art, account data, scripts, audio or remote fonts.
    format!(r##"<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="1350" viewBox="0 0 1080 1350">
<defs><linearGradient id="bg" x2="1" y2="1"><stop stop-color="#17142c"/><stop offset="1" stop-color="#3a2658"/></linearGradient></defs>
<rect width="1080" height="1350" fill="url(#bg)"/><circle cx="900" cy="300" r="340" fill="#a78af7" opacity=".12"/><circle cx="160" cy="1100" r="360" fill="#8a66db" opacity=".17"/>
<g fill="white" font-family="sans-serif"><text x="92" y="155" font-size="46" font-weight="bold">VYN · RECAP</text>
<text x="92" y="238" font-size="37" opacity=".75">{}</text>
<text x="92" y="480" font-size="36" fill="#d5c6ff">{}</text>
<text x="92" y="605" font-size="52" font-weight="bold">{}</text>
<text x="92" y="694" font-size="33" opacity=".85">{}</text>
<text x="92" y="1210" font-size="31" opacity=".65">{}</text></g></svg>"##,
        text(period, 28), text(card.label, 36), text(&card.value, 24),
        text(&card.note, 36), text(crate::tr!("mobile-recap-story-local"), 36))
}

fn export_card(ctx: &egui::Context, card: &StoryCard, period: &str, png: bool) -> std::io::Result<()> {
    use std::io::Write;
    let cache = crate::data_dir().join("cache");
    std::fs::create_dir_all(&cache)?;
    let mut file = tempfile::Builder::new().prefix("Vyn-Recap-")
        .suffix(if png { ".png" } else { ".svg" }).tempfile_in(cache)?;
    if png {
        file.write_all(&recap_png::render(period, card.label, &card.value, &card.note, crate::tr!("mobile-recap-story-local"))?)?;
    } else { file.write_all(svg_card(card, period).as_bytes())?; }
    file.as_file().sync_all()?;
    let (_, path) = file.keep().map_err(|e| e.error)?;
    let ctx = ctx.clone();
    crate::documents::export(path, true, move |ok| {
        if ok {
            ctx.data_mut(|d| d.insert_temp(egui::Id::new("vyn-recap-exported"), true));
            ctx.request_repaint();
        }
    });
    Ok(())
}

fn story(app: &mut App, ui: &mut Ui, summary: &mobile_recap::Summary) {
    let period = period_label(app.mobile_recap.period);
    let id = egui::Id::new(("vyn-recap-story", period));
    let cards = story_cards(summary);
    let mut page = ui.ctx().data(|d| d.get_temp::<usize>(id)).unwrap_or(0).min(cards.len() - 1);
    let card = &cards[page];
    let col = accent(app);
    ui.add_space(16.0);
    ui.label(RichText::new(crate::tr!("mobile-recap-story"))
        .font(theme::bold(21.0)).color(ink()));
    egui::Frame::NONE.fill(theme::with_alpha(col, 0.16)).corner_radius(22)
        .inner_margin(egui::Margin::same(18)).show(ui, |ui| {
            ui.set_width(ui.available_width());
            ui.set_min_height(180.0);
            ui.label(RichText::new(format!("VYN · {}", period)).font(theme::semibold(13.0)).color(secondary()));
            ui.add_space(12.0);
            ui.label(RichText::new(card.label).font(theme::regular(15.0)).color(secondary()));
            ui.add(egui::Label::new(RichText::new(&card.value).font(theme::bold(30.0)).color(ink())).wrap());
            ui.add(egui::Label::new(RichText::new(&card.note).font(theme::regular(14.0)).color(secondary())).wrap());
        });
    ui.horizontal_wrapped(|ui| {
        if ui.add_enabled_ui(page > 0, |ui| widgets::pill(ui, "‹", None, false)).inner.clicked() {
            page -= 1;
        }
        ui.label(RichText::new(format!("{} / {}", page + 1, cards.len())).color(secondary()));
        if ui.add_enabled_ui(page + 1 < cards.len(), |ui| widgets::pill(ui, "›", None, false)).inner.clicked() {
            page += 1;
        }
        if widgets::pill(ui, crate::tr!("mobile-recap-save-png"), Some(icon::DOWNLOAD), false).clicked() {
            if export_card(ui.ctx(), card, period, true).is_err() { app.toast(crate::tr!("mobile-recap-export-error")); }
        }
        if widgets::pill(ui, crate::tr!("mobile-recap-save-svg"), None, false).clicked() {
            if export_card(ui.ctx(), card, period, false).is_err() {
                app.toast(crate::tr!("mobile-recap-export-error"));
            }
        }
    });
    ui.ctx().data_mut(|d| d.insert_temp(id, page));
    if ui.ctx().data_mut(|d| d.remove_temp::<bool>(egui::Id::new("vyn-recap-exported"))).unwrap_or(false) {
        app.toast(crate::tr!("mobile-recap-exported"));
    }
}

pub(super) fn show(app: &mut App, ui: &mut Ui) {
    pages::page_title(ui, crate::tr!("mobile-recap-title"));
    ui.add_space(10.0);
    super::home_rail(ui, "library-recap-period-controls", |ui| ui.horizontal(|ui| {
        for period in Period::ALL {
            if widgets::chip(ui, period_label(period), app.mobile_recap.period == period).clicked()
            {
                app.mobile_recap.period = period;
            }
        }
    }).inner);
    ui.add_space(18.0);
    if app.mobile_recap.load_error() {
        empty_state(
            ui,
            app.page_insets[1],
            icon::HEADPHONES,
            crate::tr!("mobile-recap-read-error"),
        );
        return;
    }
    let summary = app.mobile_recap.summary(mobile_recap::today());
    if app.mobile_recap.write_error() {
        widgets::note(
            ui,
            crate::tr!("mobile-recap-save-error"),
            theme::regular(13.0),
            secondary(),
        );
        ui.add_space(6.0);
    }
    if summary.total_ms == 0 {
        widgets::note(
            ui,
            crate::tr!("mobile-recap-explanation"),
            theme::regular(13.0),
            secondary(),
        );
        empty_state(
            ui,
            app.page_insets[1],
            icon::HEADPHONES,
            crate::tr!("mobile-recap-empty"),
        );
        return;
    }
    ui.label(
        RichText::new(crate::tr!("mobile-recap-heard"))
            .font(theme::semibold(14.0))
            .color(secondary()),
    );
    ui.label(
        RichText::new(time_text(summary.total_ms))
            .font(theme::bold(40.0))
            .color(ink()),
    );
    ui.add_space(5.0);
    widgets::note(
        ui,
        crate::tr!("mobile-recap-explanation"),
        theme::regular(13.0),
        secondary(),
    );
    story(app, ui, &summary);
    if summary.total_ms < 10_000 {
        ui.add_space(16.0);
        widgets::note(
            ui,
            crate::tr!("mobile-recap-insufficient"),
            theme::regular(14.0),
            secondary(),
        );
        return;
    }
    let col = accent(app);
    ranking(
        ui,
        crate::tr!("mobile-recap-top-tracks"),
        &summary.tracks,
        col,
    );
    ranking(
        ui,
        crate::tr!("mobile-recap-top-artists"),
        &summary.artists,
        col,
    );
    ui.add_space(10.0);
    widgets::note(
        ui,
        crate::tr!("mobile-recap-shared-credit"),
        theme::regular(12.0),
        secondary(),
    );
    if summary.limited {
        widgets::note(
            ui,
            crate::tr!("mobile-recap-limited"),
            theme::regular(12.0),
            secondary(),
        );
    }
}

#[cfg(test)]
mod story_tests {
    use super::*;

    #[test]
    fn share_xml_escapes_names_and_strips_controls() {
        assert_eq!(xml_text("<&>\"'\n"), "&lt;&amp;&gt;&quot;&apos;");
    }

    #[test]
    fn below_threshold_has_no_invented_rankings() {
        let mut s = mobile_recap::Summary::default();
        s.total_ms = 9_999;
        s.tracks.push(Rank { title: "Synthetic".into(), subtitle: String::new(), ms: 9_999 });
        // A low-data period is time only, despite having one partial ranking.
        assert_eq!(story_cards(&s).len(), 1);
        s.total_ms = 10_000;
        assert_eq!(story_cards(&s).len(), 2);
        assert_eq!(story_cards(&s)[1].value, "Synthetic");
    }
}
