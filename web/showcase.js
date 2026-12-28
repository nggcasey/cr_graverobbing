'use strict';
/*
 * Titles, captions and the black between scenes of the showcase videos. Sounds, screen effects, the brochure and the
 * admin panel are app.js itself, so the video shows the real thing.
 */
(() => {
  // Other scripts' HUDs would be in the picture, so their frames are hidden while filming.
  const hidden = [];
  function others(show) {
    if (show) { for (const [frame, was] of hidden.splice(0)) frame.style.visibility = was; return true; }
    if (hidden.length) return true;
    try {
      if (window.parent === window) return false;
      for (const frame of window.parent.document.querySelectorAll('iframe')) {
        if (frame.contentWindow === window) continue;
        hidden.push([frame, frame.style.visibility]);
        frame.style.visibility = 'hidden';
      }
      return true;
    } catch { return false; }
  }
  window.addEventListener('pagehide', () => others(true));

  const fill = (box, ...texts) => [...box.children].forEach((node, i) => { node.textContent = texts[i] || ''; });
  const timers = {};
  function during(box, ms) {
    clearTimeout(timers[box.id]);
    box.classList.add('on');
    if (ms) timers[box.id] = setTimeout(() => box.classList.remove('on'), ms);
  }
  const off = (box) => { clearTimeout(timers[box.id]); box.classList.remove('on'); };

  function black({ on, ms }) {
    const box = $('scBlack'), from = getComputedStyle(box).opacity;
    box.getAnimations().forEach((a) => a.cancel());
    box.style.opacity = on ? 1 : 0;
    if (ms) box.animate([{ opacity: from }, { opacity: on ? 1 : 0 }], { duration: ms, easing: 'ease-in-out' });
  }

  function loot({ items }) {
    $('scLoot').replaceChildren(...(items || []).map(([name, label, tier, note], i) => {
      const row = document.createElement('div'), img = document.createElement('img'), text = document.createElement('p');
      const b = document.createElement('b'), small = document.createElement('small');
      row.className = tier; b.textContent = label; small.textContent = note || tier[0].toUpperCase() + tier.slice(1);
      img.onerror = () => { img.style.visibility = 'hidden'; };
      img.src = `https://cfx-nui-ox_inventory/web/images/${name}.png`;
      text.style.margin = 0; text.append(b, small); row.append(img, text);
      row.animate([{ opacity: 0, transform: 'translateX(3vh)' }, { opacity: 1, transform: 'none' }], { duration: 350, delay: i * 420, fill: 'backwards', easing: 'ease-out' });
      return row;
    }));
  }

  function choice({ options }) {
    $('scChoice').replaceChildren(...(options || []).map(([key, label], i) => {
      const row = document.createElement('div'), cap = document.createElement('kbd');
      cap.textContent = key; row.append(cap, label);
      row.animate([{ opacity: 0, transform: 'translateY(2vh)' }, { opacity: 1, transform: 'none' }], { duration: 350, delay: i * 250, fill: 'backwards', easing: 'ease-out' });
      return row;
    }));
  }

  function clear() {
    ['scCaption', 'scTitle', 'scSlate'].forEach((id) => off($(id)));
    loot({}); choice({}); black({ on: false });
    $('scText').getAnimations().forEach((a) => a.cancel());
    $('sc').classList.remove('wide');
    window.postMessage({ action: 'close' }); window.postMessage({ action: 'brochure' });
    window.postMessage({ action: 'dread', value: 0 }); window.postMessage({ action: 'glow', ms: 0 });
  }

  const show = {
    start: () => { $('sc').classList.add('live'); post('showcaseReady', { alone: others(false) }).catch(() => {}); },
    end: () => { clear(); others(true); $('sc').classList.remove('live'); },
    wide: ({ on }) => $('sc').classList.toggle('wide', on),
    black, loot, choice, clear,
    caption: ({ title, text, ms, low }) => {
      const box = $('scCaption');
      if (!title) return off(box);
      box.classList.toggle('low', !!low); fill(box, title, text); during(box, ms);
    },
    title: ({ title, text, small, ms, dim }) => { if (!title) return off($('scTitle')); $('scTitle').classList.toggle('dim', !!dim); fill($('scTitle'), title, text, small); during($('scTitle'), ms); },
    slate: ({ number, text }) => { if (!number) return off($('scSlate')); fill($('scSlate'), String(number), text); during($('scSlate')); },
    phone: ({ text, ms }) => {
      $('scText').textContent = text;
      $('scText').animate([{ opacity: 0, transform: 'translateY(2vh)' }, { opacity: 1, transform: 'none', offset: 0.06 }, { opacity: 1, offset: 0.94 }, { opacity: 0 }], { duration: ms });
    },
    // these use functions of app.js
    page: ({ id, ms }) => {
      go(id);
      const box = $('page'), far = Math.min(box.scrollHeight - box.clientHeight, 420), from = performance.now();
      const step = (now) => { const t = Math.min(1, Math.max(0, (now - from - 700) / (ms - 700))); box.scrollTop = far * t * t * (3 - 2 * t); if (t < 1 && !$('panel').hidden) requestAnimationFrame(step); };
      if (far > 0) requestAnimationFrame(step);
    },
    // brings the "try it" buttons into view and rings one of them, without pressing it
    demo: ({ id, button }) => {
      const page = $('page');
      const find = () => [...page.querySelectorAll('.tools button')].find((b) => b.textContent.trim() === button);
      if (!find()) go(id);
      page.querySelectorAll('.scDemo').forEach((b) => b.classList.remove('scDemo'));
      const target = find();
      if (!target) return console.error(`showcase: no "${button}" button on the ${id} page`);
      target.classList.add('scDemo');
      target.parentElement.scrollIntoView({ block: 'center', behavior: 'smooth' });
    },
    unfold: ({ side }) => unfold(side),
  };
  window.addEventListener('message', ({ data: m }) => {
    if (!m || !m.show || !show[m.show]) return;
    try { show[m.show](m); } catch (e) { console.error(`showcase: ${m.show} failed: ${e}`); }
  });
})();
