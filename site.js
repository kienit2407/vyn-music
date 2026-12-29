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

  // The site's directional glow, screenshot selection, animated FAQ and engine-beam
  // patterns are adapted from Aeri's GPL-3.0 site/main.js, a5bff248.
  function installInteractions(reduced) {
    if (!document.body.classList.contains('homepage')) return;
    const all = (selector, from = document) => [...from.querySelectorAll(selector)];
    const one = (selector, from = document) => from.querySelector(selector);
    const clamp = (n, lo, hi) => Math.max(lo, Math.min(hi, n));
    const fine = matchMedia('(hover: hover) and (pointer: fine)');
    all('.feature-grid').forEach(grid => all('[data-reveal]', grid).forEach((el, i) => el.style.setProperty('--rise-delay', `${(i % 3) * 70}ms`)));

    // Directional glow is painted only near the pointer and runs only until it settles.
    const cards = all('[data-glow]');
    let mx = -10000, my = -10000, glowFrame = 0;
    const angles = new WeakMap();
    const clearGlow = () => {
      cancelAnimationFrame(glowFrame); glowFrame = 0;
      cards.forEach(el => el.style.setProperty('--glow-active', '0'));
    };
    const paintGlow = () => {
      glowFrame = 0;
      if (reduced.matches || !fine.matches || document.hidden) { clearGlow(); return; }
      let moving = false;
      for (const el of cards) {
        const r = el.getBoundingClientRect(), cx = r.left + r.width / 2, cy = r.top + r.height / 2;
        const near = r.bottom > 0 && r.top < innerHeight && mx > r.left - 48 && mx < r.right + 48 && my > r.top - 48 && my < r.bottom + 48;
        el.style.setProperty('--glow-active', near ? '1' : '0');
        if (!near) continue;
        const target = Math.atan2(my - cy, mx - cx) * 180 / Math.PI + 90;
        const previous = angles.get(el) ?? target;
        const delta = ((target - previous + 540) % 360) - 180;
        const next = previous + delta * .14;
        angles.set(el, next);
        el.style.setProperty('--glow-angle', `${next.toFixed(2)}deg`);
        if (Math.abs(delta) > .3) moving = true;
      }
      if (moving) glowFrame = requestAnimationFrame(paintGlow);
    };
    const pokeGlow = () => { if (mx > -5000 && !glowFrame && fine.matches && !reduced.matches && !document.hidden) glowFrame = requestAnimationFrame(paintGlow); };
    if (cards.length) {
      document.addEventListener('pointermove', event => { if (event.pointerType !== 'touch') { mx = event.clientX; my = event.clientY; pokeGlow(); } }, { passive: true });
      document.addEventListener('pointerleave', () => { mx = my = -10000; clearGlow(); });
      addEventListener('scroll', pokeGlow, { passive: true });
      document.addEventListener('visibilitychange', () => { if (document.hidden) clearGlow(); });
      reduced.addEventListener?.('change', clearGlow); fine.addEventListener?.('change', clearGlow);
    }

    const previews = one('[data-preview-switch]');
    if (previews) {
      const figure = previews.closest('.app-preview'), buttons = all('[data-preview-mode]', previews);
      const select = mode => { figure.dataset.previewChoice = mode; buttons.forEach(b => b.setAttribute('aria-pressed', String(b.dataset.previewMode === mode))); };
      buttons.forEach(b => b.addEventListener('click', () => select(b.dataset.previewMode)));
      select('both'); previews.hidden = false;
    }

    // The only timeline is a silent, original website illustration. Nothing requests or plays audio.
    const demo = one('.lyric-demo');
    const range = demo && one('[data-demo-seek]', demo), play = demo && one('[data-demo-play]', demo), timeEl = demo && one('[data-demo-time]', demo);
    const lines = demo ? all('[data-demo-line]', demo) : [];
    if (demo && range && play && timeEl && lines.length) {
      let t = 12, playing = !reduced.matches, visible = false, seeking = false, raf = 0, last = 0, drawn = -1, previousActive = -1;
      const render = () => {
        const active = Math.min(lines.length - 1, Math.floor(t / 6));
        if (active !== previousActive) {
          lines.forEach((line,i) => {
            line.classList.toggle('is-current', i === active); line.classList.toggle('is-past', i < active);
            if (i === active) line.setAttribute('aria-current','true'); else line.removeAttribute('aria-current');
          });
          previousActive = active;
        }
        lines[active].style.setProperty('--lyric-fill', `${clamp((t-active*6)/5*100,0,100).toFixed(1)}%`);
        const value = t.toFixed(1);
        if (Number(range.value) !== Number(value)) range.value = value;
        const sec = Math.floor(t);
        if (sec !== drawn) { timeEl.textContent = `0:${String(sec).padStart(2,'0')}`; range.setAttribute('aria-valuetext', `${sec} of 30 seconds`); drawn = sec; }
      };
      const active = () => visible && playing && !document.hidden && !seeking;
      const sync = () => {
        demo.classList.toggle('is-demo-playing', active() && !reduced.matches);
        play.setAttribute('aria-pressed',String(playing)); play.setAttribute('aria-label',playing?'Pause silent preview':'Play silent preview');
        one('use',play)?.setAttribute('href',playing?'#icon-pause':'#icon-play');
        if (active()) { if (!raf) { last = 0; raf = requestAnimationFrame(loop); } }
        else { cancelAnimationFrame(raf); raf = 0; last = 0; }
      };
      const loop = now => {
        raf = 0;
        if (!active()) { last = 0; return; }
        if (!last || now-last >= 1000/30-1) { if (last) t=(t+Math.min(.1,(now-last)/1000))%30; last=now; render(); }
        raf=requestAnimationFrame(loop);
      };
      play.addEventListener('click',() => { playing=!playing; sync(); });
      lines.forEach(line => { line.disabled=false; line.addEventListener('click', () => { t=Number(line.dataset.demoLine)+.03; render(); if (!reduced.matches) playing=true; sync(); }); });
      range.addEventListener('input',() => { t=clamp(Number(range.value),0,29.999); render(); });
      range.addEventListener('pointerdown',() => { seeking=true; sync(); });
      const release = () => { if (seeking) { seeking=false; sync(); } };
      addEventListener('pointerup',release,{passive:true}); addEventListener('pointercancel',release,{passive:true});
      range.addEventListener('blur',release);
      if ('IntersectionObserver' in window) new IntersectionObserver(entries => { visible=entries[0]?.isIntersecting===true; sync(); },{threshold:.15}).observe(demo);
      else { visible=true; playing=false; }
      document.addEventListener('visibilitychange',sync);
      reduced.addEventListener?.('change',() => { if (reduced.matches) playing=false; sync(); });
      one('.demo-static-rail',demo).hidden=true; one('.demo-transport',demo).hidden=false;
      render(); sync();
    }

    const themeButtons = all('[data-theme-select]');
    if (demo && themeButtons.length) {
      const radios = all('input[name="lyric-color"]',demo), note=one('[data-theme-note]');
      const choose = name => {
        const radio=radios.find(r=>r.id===`look-${name}`); if (!radio) return;
        radio.checked=true;
        themeButtons.forEach(b=>{const on=b.dataset.themeSelect===name;b.setAttribute('aria-pressed',String(on));b.closest('.theme-sample').classList.toggle('is-chosen',on);});
        if(note) note.textContent=`${name[0].toUpperCase()}${name.slice(1)} selected for the silent preview.`;
      };
      radios.forEach(r=>r.addEventListener('change',()=>{ if(r.checked) choose(r.id.slice(5)); }));
      themeButtons.forEach(b=>{b.hidden=false;b.addEventListener('click',()=>choose(b.dataset.themeSelect));});
      if(note) note.hidden=false;
      choose(radios.find(r=>r.checked)?.id.slice(5)||'ocean');
    }
    const iconButtons=all('[data-icon-select]'), iconPreview=one('[data-launcher-preview]'), iconName=one('[data-launcher-name]');
    if(iconButtons.length&&iconPreview&&iconName){
      iconPreview.closest('.launcher-preview').hidden=false;
      let selected='Vyn', anim;
      const choose=b=>{
        iconButtons.forEach(x=>{const on=x===b;x.setAttribute('aria-pressed',String(on));x.closest('figure').classList.toggle('is-chosen',on);});
        if(selected===b.dataset.iconSelect)return;
        selected=b.dataset.iconSelect; iconName.textContent=selected; iconPreview.src=b.dataset.iconSrc;
        anim?.cancel(); if(!reduced.matches&&iconPreview.animate) anim=iconPreview.animate([{opacity:.35,transform:'scale(.9)'},{opacity:1,transform:'scale(1)'}],{duration:420,easing:'cubic-bezier(.16,1,.3,1)'});
      };
      iconButtons.forEach(b=>{b.hidden=false;b.addEventListener('click',()=>choose(b));});choose(iconButtons[0]);
    }

    const observeMotion = el => {
      if(!el||!('IntersectionObserver' in window))return;
      let visible=false;
      const sync=()=>el.classList.toggle('is-motion-active',visible&&!document.hidden&&!reduced.matches);
      new IntersectionObserver(entries=>{visible=entries[0]?.isIntersecting===true;sync();},{threshold:.12}).observe(el);
      reduced.addEventListener?.('change',sync); document.addEventListener('visibilitychange',sync);
    };
    observeMotion(one('.disc-feature'));
    const diagram=one('.engine-diagram');
    if(diagram&&'ResizeObserver' in window){
      const ns='http://www.w3.org/2000/svg', svg=document.createElementNS(ns,'svg');svg.classList.add('engine-beams');svg.setAttribute('aria-hidden','true');diagram.prepend(svg);
      const build=()=>{
        svg.replaceChildren();const wide=innerWidth>760;diagram.classList.toggle('has-beams',wide);if(!wide)return;
        const box=diagram.getBoundingClientRect(),hub=one('.engine-hub',diagram).getBoundingClientRect();if(!box.width||!box.height)return;
        svg.setAttribute('viewBox',`0 0 ${box.width} ${box.height}`);
        const pt=(r,side)=>[ (side==='l'?r.left:r.right)-box.left,r.top-box.top+r.height/2 ];
        const beam=(from,to,i,color)=>{
          const [x1,y1]=from,[x2,y2]=to,mid=(x1+x2)/2,d=`M${x1},${y1} C${mid},${y1} ${mid},${y2} ${x2},${y2}`;
          for(const kind of ['beam-track','beam-pulse']){const path=document.createElementNS(ns,'path');path.setAttribute('d',d);path.setAttribute('class',kind);if(kind==='beam-pulse'){path.setAttribute('pathLength','1000');path.style.setProperty('--beam-color',color);path.style.setProperty('--beam-delay',`${i*.48}s`);path.style.setProperty('--beam-duration',`${3.2+(i%3)*.5}s`);}svg.append(path);}
        };
        const cols=all('.engine-column',diagram);all('.engine-node',cols[0]).forEach((node,i)=>beam(pt(node.getBoundingClientRect(),'r'),pt(hub,'l'),i,'#a78eff'));all('.engine-node',cols[1]).forEach((node,i)=>beam(pt(hub,'r'),pt(node.getBoundingClientRect(),'l'),i+3,'#81caff'));
      };
      new ResizeObserver(build).observe(diagram);addEventListener('resize',build,{passive:true});document.fonts?.ready.then(build);build();observeMotion(diagram);
    }

    // Native details remain readable without scripts; height is animated both ways.
    const faqs=all('.faq-list details'), animations=new WeakMap();
    const setFaq=(item,open)=>{
      const body=one('.faq-answer',item);if(!body)return;
      const from=item.open?body.getBoundingClientRect().height:0;animations.get(item)?.cancel();item.classList.toggle('is-open',open);if(open)item.open=true;
      if(reduced.matches||!body.animate){item.open=open;animations.delete(item);return;}
      const to=open?body.scrollHeight:0, animation=body.animate([{height:`${from}px`,opacity:open?Math.min(1,from/Math.max(1,to)):1},{height:`${to}px`,opacity:open?1:0}],{duration:380,easing:'cubic-bezier(.16,1,.3,1)'});
      animations.set(item,animation);animation.onfinish=()=>{if(animations.get(item)!==animation)return;animations.delete(item);item.open=open;};
    };
    faqs.forEach(item=>{item.classList.add('js-accordion');item.classList.toggle('is-open',item.open);one('summary',item).addEventListener('click',event=>{event.preventDefault();const open=!item.classList.contains('is-open');if(open)faqs.forEach(other=>{if(other!==item&&other.classList.contains('is-open'))setFaq(other,false);});setFaq(item,open);});});
    reduced.addEventListener?.('change',()=>{if(reduced.matches)faqs.forEach(item=>{animations.get(item)?.cancel();animations.delete(item);item.open=item.classList.contains('is-open');});});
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
    installInteractions(reduced);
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
    const setText = (nodes, value) => nodes.forEach(node => {
      if (node.textContent === value) return;
      node.textContent = value;
      if (!reduced.matches && node.animate) node.animate([{opacity:.35,transform:'translateY(3px)'},{opacity:1,transform:'translateY(0)'}],{duration:300,easing:'cubic-bezier(.16,1,.3,1)'});
    });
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
