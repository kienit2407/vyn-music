/* Native scroll, progressive motion, and public GitHub metadata. */
(() => {
  'use strict';

  // Hero Kawarp algorithm adapted from Aeri / ytm-rs (GPL-3.0-only),
  // grapedjuice/aeri site/main.js at a5bff248. Vyn's texture and lifecycle are original.
  // A low-resolution shader, bilinearly upscaled by the canvas, is the blur itself.
  function heroWarp(canvas, reduced) {
    if (!canvas) return;
    const gl = canvas.getContext('webgl', {
      antialias: false, alpha: false, preserveDrawingBuffer: false, powerPreference: 'low-power'
    });
    if (!gl) return; // CSS is the complete static fallback.
    const glslVertex = 'attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}';
    const glslFragment = `precision mediump float;
      uniform sampler2D tex;uniform vec2 res;uniform float t,sat;
      vec2 rot(vec2 v,float a){float c=cos(a),s=sin(a);return mat2(c,-s,s,c)*v;}
      vec3 layer(vec2 uv,float sp,float sc,float ph){
        vec2 q=rot(uv-.5,t*sp+ph)*sc;
        q+=.09*vec2(sin(q.y*4.+t*.7+ph),cos(q.x*3.5-t*.6+ph));
        return texture2D(tex,q+.5,4.5).rgb;}
      void main(){
        vec2 uv=gl_FragCoord.xy/res;float asp=res.x/res.y;
        vec2 u=vec2((uv.x-.5)*max(asp,1.)+.5,(uv.y-.5)*max(1./asp,1.)+.5);
        vec3 c=layer(u,.05,1.1,0.)*.45+layer(u,-.035,.75,2.1)*.35+layer(u,.022,1.6,4.2)*.2;
        float l=dot(c,vec3(.299,.587,.114));c=mix(vec3(l),c,sat);
        float v=1.-smoothstep(.25,1.25,length(uv-.5));c*=mix(.55,1.,v);
        gl_FragColor=vec4(c,1.);
      }`;
    const compile = (type, source) => {
      const sh = gl.createShader(type);
      if (!sh) return null;
      gl.shaderSource(sh, source);
      gl.compileShader(sh);
      return gl.getShaderParameter(sh, gl.COMPILE_STATUS) ? sh : (gl.deleteShader(sh), null);
    };
    const vertex = compile(gl.VERTEX_SHADER, glslVertex), fragment = compile(gl.FRAGMENT_SHADER, glslFragment);
    if (!vertex || !fragment) return;
    const program = gl.createProgram();
    if (!program) return;
    gl.attachShader(program, vertex); gl.attachShader(program, fragment); gl.linkProgram(program);
    gl.deleteShader(vertex); gl.deleteShader(fragment);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) { gl.deleteProgram(program); return; }
    gl.useProgram(program);
    const triangle = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, triangle);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const position = gl.getAttribLocation(program, 'p');
    gl.enableVertexAttribArray(position); gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);
    // Procedural, self-authored color field; no images, media, network or user information.
    const art = document.createElement('canvas'); art.width = art.height = 512;
    const brush = art.getContext('2d');
    if (!brush) return;
    brush.fillStyle = '#140e32'; brush.fillRect(0, 0, 512, 512);
    const blob = (x, y, r, color) => {
      const gradient = brush.createRadialGradient(x * 512, y * 512, 0, x * 512, y * 512, r * 512);
      gradient.addColorStop(0, color); gradient.addColorStop(1, 'rgba(0,0,0,0)');
      brush.fillStyle = gradient; brush.fillRect(0, 0, 512, 512);
    };
    blob(.28, .32, .5, '#5345c2');
    blob(.78, .26, .38, '#8655c2');
    blob(.62, .82, .42, '#3565ba');
    blob(.12, .86, .36, '#321961');
    blob(.52, .50, .16, '#bba0ff');
    blob(.9, .70, .3, '#235f99');
    const texture = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.MIRRORED_REPEAT);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.MIRRORED_REPEAT);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, art); gl.generateMipmap(gl.TEXTURE_2D);
    const res = gl.getUniformLocation(program, 'res'), time = gl.getUniformLocation(program, 't');
    gl.uniform1f(gl.getUniformLocation(program, 'sat'), 1.35);
    gl.uniform1i(gl.getUniformLocation(program, 'tex'), 0);
    let raf = 0, lost = false, visible = true, last = 0, phase = 20;
    const draw = () => {
      if (lost || gl.isContextLost()) return;
      gl.uniform2f(res, canvas.width, canvas.height);
      gl.uniform1f(time, phase * 1.4);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      canvas.classList.add('is-ready');
    };
    const resize = () => {
      if (lost) return;
      const rect = canvas.getBoundingClientRect();
      if (!rect.width || !rect.height) return;
      // The reference renders at 14% of CSS pixels; cap exceptional desktop sizes.
      const w = Math.min(480, Math.max(32, Math.round(rect.width * .14)));
      const h = Math.min(320, Math.max(32, Math.round(rect.height * .14)));
      if (canvas.width !== w) canvas.width = w;
      if (canvas.height !== h) canvas.height = h;
      gl.viewport(0, 0, w, h); draw();
    };
    const shouldAnimate = () => !lost && !reduced.matches && visible && !document.hidden;
    const stop = () => { cancelAnimationFrame(raf); raf = 0; last = 0; };
    const loop = now => {
      raf = 0;
      if (!shouldAnimate()) { last = 0; return; }
      if (!last || now - last >= 1000 / 30 - 1) {
        // Pause the phase offscreen/hidden instead of jumping when the page comes back.
        if (last) phase += Math.min(.1, (now - last) / 1000);
        draw(); last = now;
      }
      raf = requestAnimationFrame(loop);
    };
    const sync = () => {
      if (shouldAnimate()) { if (!raf) raf = requestAnimationFrame(loop); }
      else stop();
    };
    if ('ResizeObserver' in window) new ResizeObserver(resize).observe(canvas);
    else addEventListener('resize', resize, { passive: true });
    if ('IntersectionObserver' in window) new IntersectionObserver(entries => {
      visible = entries[0]?.isIntersecting === true; sync();
    }).observe(canvas);
    document.addEventListener('visibilitychange', sync);
    reduced.addEventListener?.('change', sync);
    canvas.addEventListener('webglcontextlost', () => { lost = true; stop(); canvas.classList.remove('is-ready'); });
    resize(); sync();
  }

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
      }, { rootMargin: '0px 0px -8% 0px' });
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

    // Same Lenis 1.3.26 scroll settings as Aeri's GPL-3.0 site:
    // https://github.com/grapedjuice/aeri (Lenis itself is MIT; see vendor license).
    let lenis = null, scrollFrame = 0;
    const header = document.querySelector('.site-header');
    const frame = document.querySelector('[data-scrollframe]');
    const device = document.querySelector('[data-device]');
    const updateStage = () => {
      header?.classList.toggle('is-scrolled', scrollY > 24);
      if (!frame || !device) return;
      if (reduced.matches || innerWidth <= 700) {
        device.style.setProperty('--rot', '0deg');
        device.style.setProperty('--scale', '1');
        return;
      }
      const p = Math.min(1, Math.max(0, (innerHeight - frame.getBoundingClientRect().top) / (innerHeight * 1.25)));
      const ease = 1 - (1 - p) ** 2;
      device.style.setProperty('--rot', `${(22 * (1 - ease)).toFixed(2)}deg`);
      device.style.setProperty('--scale', (1.04 - .04 * ease).toFixed(4));
    };
    const setupScroll = () => {
      cancelAnimationFrame(scrollFrame);
      lenis?.destroy();
      lenis = null;
      if (!reduced.matches && typeof window.Lenis === 'function') {
        lenis = new window.Lenis({ lerp: 0.11, wheelMultiplier: 1 });
        const tick = time => {
          if (!lenis) return;
          lenis.raf(time);
          scrollFrame = requestAnimationFrame(tick);
        };
        lenis.on('scroll', updateStage);
        scrollFrame = requestAnimationFrame(tick);
      }
      updateStage();
    };
    setupScroll();
    reduced.addEventListener?.('change', setupScroll);
    addEventListener('scroll', () => { if (!lenis) updateStage(); }, { passive: true });
    addEventListener('resize', updateStage, { passive: true });
    document.addEventListener('click', event => {
      const link = event.target.closest?.('a[href^="#"]');
      if (!lenis || !link || link.classList.contains('skip-link') || event.defaultPrevented || event.button !== 0 || event.ctrlKey || event.shiftKey || event.metaKey || event.altKey) return;
      const id = link.getAttribute('href');
      const target = id.length > 1 ? document.getElementById(id.slice(1)) : null;
      if (!target) return;
      event.preventDefault();
      target.classList.add('is-visible');
      target.setAttribute('tabindex', '-1');
      target.focus({ preventScroll: true });
      // Lenis already accounts for the root scroll-padding; no second header offset.
      lenis.scrollTo(id === '#top' ? 0 : target, { duration: 1.4 });
      history.replaceState(null, '', id);
    });
    heroWarp(document.querySelector('[data-warp="hero"]'), reduced);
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
