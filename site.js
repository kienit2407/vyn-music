/* Native scroll, progressive motion, and public GitHub metadata. */
(() => {
  'use strict';

  const start = () => {
    const root = document.documentElement;
    const reduced = matchMedia('(prefers-reduced-motion: reduce)');
    const reveals = [...document.querySelectorAll('[data-reveal]')];
    let observer;

    const configureMotion = () => {
      observer?.disconnect();
      if (reduced.matches || !('IntersectionObserver' in window)) {
        root.classList.remove('js-motion');
        return;
      }
      observer = new IntersectionObserver(entries => {
        for (const { target, isIntersecting } of entries) {
          if (isIntersecting) {
            target.classList.add('is-visible');
            observer.unobserve(target);
          }
        }
      }, { rootMargin: '0px 0px -5% 0px' });
      for (const target of reveals) {
        if (target.classList.contains('is-visible')) continue;
        // Keep the initial viewport and a direct anchor jump readable immediately.
        if (target.getBoundingClientRect().top < window.innerHeight) {
          target.classList.add('is-visible');
        } else {
          observer.observe(target);
        }
      }
      root.classList.add('js-motion');
    };
    configureMotion();
    reduced.addEventListener?.('change', configureMotion);
    document.addEventListener('focusin', event => {
      const target = event.target.closest?.('[data-reveal]');
      if (target) target.classList.add('is-visible');
    });

    const progress = document.querySelector('[data-scroll-progress]');
    if (progress) {
      let scheduled = false;
      const draw = () => {
        scheduled = false;
        const max = root.scrollHeight - root.clientHeight;
        const fraction = max > 0 ? Math.min(1, Math.max(0, window.scrollY / max)) : 0;
        progress.style.transform = `scaleX(${fraction})`;
      };
      const update = () => {
        if (scheduled) return;
        scheduled = true;
        requestAnimationFrame(draw);
      };
      addEventListener('scroll', update, { passive: true });
      addEventListener('resize', update, { passive: true });
      addEventListener('pageshow', update);
      if ('ResizeObserver' in window) new ResizeObserver(update).observe(document.body);
      update();
    }

    const stars = [...document.querySelectorAll('[data-github-stat="stars"]')];
    const forks = [...document.querySelectorAll('[data-github-stat="forks"]')];
    const releases = [...document.querySelectorAll('[data-github-stat="release"]')];
    if (!stars.length && !forks.length && !releases.length) return;

    const status = document.querySelector('[data-github-status]');
    const endpoint = 'https://api.github.com/repos/kienit2407/vyn-music';
    const ttl = 120_000;
    const key = 'vyn-public-github-v1';
    let cache = null;
    let fetching = false;
    let lastAttempt = 0;
    let lastSuccess = 0;
    const formatter = new Intl.NumberFormat(document.documentElement.lang || undefined);
    const validCount = n => Number.isSafeInteger(n) && n >= 0;
    const validStats = data => data && validCount(data.stars) && validCount(data.forks);
    const setText = (nodes, value) => nodes.forEach(node => { node.textContent = value; });
    const setStatus = value => { if (status) status.textContent = value; };
    const display = data => {
      if (validStats(data.stats)) {
        setText(stars, formatter.format(data.stats.stars));
        setText(forks, formatter.format(data.stats.forks));
      }
      if (typeof data.release === 'string' && data.release.trim()) {
        setText(releases, data.release);
      }
    };
    try {
      const saved = JSON.parse(sessionStorage.getItem(key) || 'null');
      if (saved && Number.isFinite(saved.at) && Date.now() - saved.at >= 0 && Date.now() - saved.at < ttl) {
        cache = saved;
        display(cache);
        lastSuccess = cache.at;
      }
    } catch (_) { /* Storage may be disabled. The network is still optional. */ }

    const get = async url => {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 6500);
      try {
        const response = await fetch(url, {
          signal: controller.signal,
          credentials: 'omit',
          referrerPolicy: 'no-referrer',
          headers: { Accept: 'application/vnd.github+json' }
        });
        if (url.endsWith('/releases/latest') && response.status === 404) return null;
        if (!response.ok) throw new Error(`GitHub HTTP ${response.status}`);
        return await response.json();
      } finally {
        clearTimeout(timer);
      }
    };

    const refresh = async () => {
      const now = Date.now();
      if (fetching || document.hidden || now - lastSuccess < ttl || now - lastAttempt < ttl) return;
      fetching = true;
      lastAttempt = now;
      try {
        const [repository, release] = await Promise.allSettled([
          get(endpoint),
          releases.length ? get(`${endpoint}/releases/latest`) : Promise.resolve(null)
        ]);
        let stats = cache?.stats;
        if (repository.status === 'fulfilled') {
          const data = repository.value;
          if (validCount(data?.stargazers_count) && validCount(data?.forks_count)) {
            stats = { stars: data.stargazers_count, forks: data.forks_count };
          } else {
            throw new Error('GitHub response did not contain counts');
          }
        } else if (!validStats(stats)) {
          throw repository.reason;
        }
        const tag = release.status === 'fulfilled' ? release.value?.tag_name : cache?.release;
        const updated = { at: Date.now(), stats, release: typeof tag === 'string' ? tag : null };
        cache = updated;
        display(updated);
        if (repository.status === 'fulfilled') {
          lastSuccess = updated.at;
          try { sessionStorage.setItem(key, JSON.stringify(updated)); } catch (_) { /* optional */ }
          setStatus('');
        } else {
          setStatus('Showing last available counts. View GitHub for the latest.');
        }
      } catch (_) {
        setStatus(validStats(cache?.stats)
          ? 'Showing last available counts. View GitHub for the latest.'
          : 'Live counts unavailable. View GitHub for the latest.');
      } finally {
        fetching = false;
      }
    };
    refresh();
    document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });
    addEventListener('online', refresh);
  };

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start, { once: true });
  else start();
})();
