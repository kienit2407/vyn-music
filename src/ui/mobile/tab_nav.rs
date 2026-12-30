//! A tab owns its route, history and draft. Page models and queued actions remain shared.
use super::{App, LibTab, Page, State, Tab};
use crate::{backend::Resp, model::Card, ytm::Suggestion};
use std::mem;

#[derive(Default)]
pub(in crate::ui) struct TabMemory {
    routes: [Option<Route>; 4],
    generation: u64,
}

struct Route {
    page: Page,
    back: Vec<Page>,
    forward: Vec<Page>,
    draft: String,
    suggestions: (String, Vec<Suggestion>, Vec<Card>),
    suggest_round: u64,
    suggest_due: Option<f64>,
    suggest_sel: Option<usize>,
    search_landing: bool,
    scope: crate::ytm::Scope,
    load: u64,
    waiting: bool,
    failed: bool,
    offline: bool,
    list_filter: (Option<Page>, String),
}

pub(super) fn navigation_id(app: &App) -> egui::Id {
    egui::Id::unique(("mobile-navigation", app.mobile_tabs.generation))
}

pub(in crate::ui) fn forget_tabs(app: &mut App) {
    super::device_library::reset_source(app);
    app.mobile_tabs.routes = Default::default();
    app.mobile_tabs.generation = app.mobile_tabs.generation.wrapping_add(1);
    app.page = Page::Home;
    app.back.clear();
    app.forward.clear();
    app.reset_search();
    app.search_all = None;
    app.search = None;
    app.explore = None;
    app.mood = None;
    app.page_changed = -1.0;
    app.selection.clear();
    app.find.swap_mobile_filter(&mut Default::default());
    app.loading = false;
    app.load_failed = false;
    app.offline = false;
}

fn root(tab: Tab) -> Page {
    match tab {
        Tab::Home => Page::Home,
        Tab::Explore => Page::Explore,
        Tab::Search => Page::Search(String::new()),
        Tab::Library => Page::Library(LibTab::Playlists),
    }
}

pub(super) fn cached(app: &App) -> bool {
    if matches!(app.page, Page::Library(_)) { return super::device_library::cached(app); }
    if let Some(id) = app.page_list() {
        return app.opened(id).is_some()
            || (!app.logged_in && matches!(app.page, Page::Library(_)));
    }
    match &app.page {
        Page::Home => app.home.is_some(),
        Page::ListenAgain(params) => !app.logged_in || app.listen_again_loaded(params),
        Page::Explore | Page::NewReleases => app.explore.is_some(),
        Page::Mood(id) => app.mood.as_ref().is_some_and(|m| &m.params == id),
        Page::Artist(id) => app.artist.as_ref().is_some_and(|a| &a.id == id),
        Page::Search(q) => {
            q.is_empty()
                || match app.scope_for(q) {
                    crate::ytm::Scope::Everywhere => {
                        app.search.as_ref().is_some_and(|s| &s.query == q)
                    }
                    scope => app.scoped.iter().any(|s| &s.query == q && s.scope == scope),
                }
        }
        Page::Library(LibTab::Downloads) => app.downloads.is_some(),
        Page::Library(_) if !app.logged_in => true,
        Page::Library(LibTab::History) => app.history.is_some(),
        Page::Library(LibTab::Uploads) => app.uploads.is_some(),
        Page::Library(_) => app.library.is_some(),
        _ => true,
    }
}

pub(super) fn select(app: &mut App, state: &mut State, tab: Tab) {
    app.np_open = false;
    app.settings_open = false;
    app.queue_open = false;
    state.tools = false;
    if state.tab == tab {
        return;
    }
    if tab == Tab::Search {
        state.search_from = state.tab;
    }

    let old_scope = match &app.page {
        Page::Search(q) => app.scope_for(q),
        _ => crate::ytm::Scope::Everywhere,
    };
    let old_tab = mem::replace(&mut state.tab, tab);
    let saved = app.mobile_tabs.routes[tab as usize].take();
    let next = saved.as_ref().map_or_else(|| root(tab), |s| s.page.clone());
    let mut list_filter = Default::default();
    app.find.swap_mobile_filter(&mut list_filter);
    app.mobile_tabs.routes[old_tab as usize] = Some(Route {
        page: mem::replace(&mut app.page, next),
        back: mem::take(&mut app.back),
        forward: mem::take(&mut app.forward),
        draft: mem::take(&mut app.search_text),
        suggestions: mem::take(&mut app.suggestions),
        suggest_round: app.suggest_round,
        suggest_due: app.suggest_due.take(),
        suggest_sel: app.suggest_sel.take(),
        search_landing: state.search_landing,
        scope: old_scope,
        load: app.page_load,
        waiting: app.loading,
        failed: app.load_failed,
        offline: app.offline,
        list_filter,
    });
    app.autoscroll.cancel();
    app.search_focused = false;
    app.search_rect = None;
    // Search entry preserves the draft; only tapping the input opens its IME.
    app.search_refocus = false;

    app.loading = false;
    app.load_failed = false;
    app.offline = false;
    app.online_check = None;
    // A deferred "open link" belongs to its originating navigation, not the next tab.
    app.link_pending.take_if(|l| {
        matches!(
            l,
            crate::link::Link::Resolve(_) | crate::link::Link::SongArtist { .. }
        )
    });
    state.search_landing = saved
        .as_ref()
        .map_or(tab == Tab::Search, |s| s.search_landing);
    state.last_page = Some(app.page.clone());

    // A switch is not a visit/refresh. Only ask for data not resident or in flight.
    super::device_library::normalize(app);
    let ready = cached(app);
    let pending = !ready
        && if let Some(id) = app.page_list() {
            app.lists.loading(id)
        } else if app.page == Page::Home {
            app.home_loading
        } else {
            saved.as_ref().is_some_and(|s| s.waiting)
        };
    if let Some(s) = &saved {
        app.page_load = s.load;
        app.load_failed = !ready && s.failed;
        app.offline = app.load_failed && s.offline;
    } else {
        app.page_load = app.next_load();
    }
    if !ready && !pending && !app.load_failed && !state.search_landing {
        app.page_loaded();
    } else {
        app.loading = pending;
    }
    if let Some(mut s) = saved {
        app.back = s.back;
        app.forward = s.forward;
        app.find.swap_mobile_filter(&mut s.list_filter);
        app.search_text = s.draft;
        if s.suggest_round == app.suggest_round {
            app.suggestions = s.suggestions;
            app.suggest_due = s.suggest_due;
            app.suggest_sel = s.suggest_sel;
        }
    }
}

/// Track completion for offscreen routes; never replay an action to recreate a tab.
pub(in crate::ui) fn note_response(app: &mut App, reply: &Resp) -> bool {
    for s in app.mobile_tabs.routes.iter_mut().flatten() {
        if let Resp::Suggest {
            query,
            round,
            terms,
            hits,
        } = reply
            && s.draft.trim() == query
            && *round == s.suggest_round
            && *round == app.suggest_round
        {
            s.suggestions = (query.clone(), terms.clone(), hits.iter().filter(|c|
                !matches!(&c.target, crate::model::Target::Song(t) if app.hide_explicit && t.explicit)
            ).cloned().collect());
            s.suggest_sel = None;
        }
        let done = match (&s.page, reply) {
            (_, Resp::LoadFailed { load, failed }) if s.load == *load => {
                s.failed = true;
                s.offline = matches!(**failed, Resp::Offline { .. });
                true
            }
            (Page::Search(q), Resp::Search(r) | Resp::SearchIn(r)) => {
                *q == r.query && s.scope == r.scope
            }
            (Page::Artist(id), Resp::Artist(a)) => id == &a.id,
            (Page::Mood(id), Resp::Mood(m)) => id == &m.params,
            (Page::ListenAgain(on), Resp::ListenAgain { params, asked, .. }) => {
                on == params && *asked == app.listen_again_asked
            }
            (Page::Explore | Page::NewReleases, Resp::Explore(_))
            | (Page::Library(LibTab::History), Resp::History(_))
            | (Page::Library(LibTab::Uploads), Resp::Uploads(_)) => true,
            (Page::Library(tab), Resp::Library(_)) => !matches!(
                tab,
                LibTab::History
                    | LibTab::Uploads
                    | LibTab::Saved
                    | LibTab::Songs
                    | LibTab::Downloads
            ),
            _ => false,
        };
        if done {
            s.waiting = false;
        }
    }
    // These models are single-entry caches. Don't replace the visible model with
    // an older request for a different page. An evicted route can reload on return.
    matches!((&app.page, reply),
        (Page::Mood(id), Resp::Mood(m)) if *id != m.params)
        || matches!((&app.page, reply), (Page::Search(q), Resp::Search(r)) if !q.is_empty() && *q != r.query)
}
impl TabMemory {
    pub(in crate::ui) fn has_search(&self, q: &str) -> bool {
        self.routes
            .iter()
            .flatten()
            .any(|s| matches!(&s.page, Page::Search(on) if on == q))
    }
}
