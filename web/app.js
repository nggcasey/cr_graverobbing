'use strict';
const RESOURCE = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'cr_graverobbing';
const $ = (id) => document.getElementById(id);

/* ---------------------------------------------------------------- sound */
const SOUNDS = ['banish', 'breath', 'clang', 'creak', 'dig_1', 'dig_2', 'dirt', 'drone_loop', 'groan_1', 'groan_2', 'groan_3', 'heartbeat_loop', 'knock', 'smash', 'snarl', 'steps', 'stinger_1', 'stinger_2', 'treasure', 'wail', 'whisper_1', 'whisper_2', 'whisper_3'];
const buffers = {}, playing = new Map();
let audio;

function ensureAudio() {
  if (audio) return;
  audio = new AudioContext();
  // keeps stacked scares from clipping
  audio.limit = audio.createDynamicsCompressor();
  audio.limit.threshold.value = -6; audio.limit.ratio.value = 12; audio.limit.attack.value = 0.002;
  audio.limit.connect(audio.destination);
  buffers.heaven = heaven(audio.sampleRate).catch(() => null);
  buffers.miracle = miracle(audio.sampleRate).catch(() => null);
  for (const name of SOUNDS) {
    buffers[name] = fetch(`sounds/${name}.ogg`).then((r) => r.arrayBuffer()).then((b) => audio.decodeAudioData(b)).catch(() => null);
  }
}

/**
 * A choir, a harp and bells, made here rather than recorded, so there are no files.
 * chords: [notes, starts, full, fades, gone]; harp and bells: [hz, at, loudness]; `end` is where the last fade begins.
 */
function compose(rate, seconds, { chords, harp = [], bells = [], end }) {
  const ctx = new OfflineAudioContext(2, rate * seconds, rate);
  const hall = ctx.createConvolver(), tail = ctx.createBuffer(2, rate * 3, rate), out = ctx.createGain(), wet = ctx.createGain();
  for (let c = 0; c < 2; c++) {
    const d = tail.getChannelData(c);
    for (let i = 0; i < d.length; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / d.length) ** 3;
  }
  hall.buffer = tail; wet.gain.value = 0.5;
  out.gain.setValueAtTime(1, end); out.gain.linearRampToValueAtTime(0, seconds - 0.05);
  hall.connect(wet).connect(out).connect(ctx.destination);
  const place = (pan) => { const p = ctx.createStereoPanner(); p.pan.value = pan; p.connect(out); p.connect(hall); return p; };

  // the choir: detuned voices through the resonances of an open "ah"
  const choir = ctx.createGain(), mouth = place(0);
  for (const [type, hz, q, level] of [['bandpass', 700, 5, 1], ['bandpass', 1150, 7, 0.5], ['bandpass', 2700, 9, 0.16], ['lowpass', 500, 1, 1]]) {
    const vowel = ctx.createBiquadFilter(), gain = ctx.createGain();
    vowel.type = type; vowel.frequency.value = hz; vowel.Q.value = q; gain.gain.value = level;
    choir.connect(vowel).connect(gain).connect(mouth);
  }
  for (const [notes, starts, full, fades, gone] of chords) {
    const swell = ctx.createGain();
    swell.gain.setValueAtTime(0, 0); swell.gain.setValueAtTime(0, starts); swell.gain.linearRampToValueAtTime(0.09, full);
    swell.gain.setValueAtTime(0.09, fades); swell.gain.linearRampToValueAtTime(0, gone);
    swell.connect(choir);
    for (const hz of notes) {
      for (const cents of [-9, 0, 8]) {
        const voice = ctx.createOscillator(), vibrato = ctx.createOscillator(), depth = ctx.createGain();
        voice.type = 'sawtooth'; voice.frequency.value = hz; voice.detune.value = cents;
        vibrato.frequency.value = 4.6 + cents / 20; depth.gain.value = 7;
        vibrato.connect(depth).connect(voice.detune);
        voice.connect(swell);
        for (const o of [voice, vibrato]) { o.start(starts); o.stop(gone + 0.1); }
      }
    }
  }

  const strike = (hz, at, loud, pan, length, partials) => {
    const hit = ctx.createGain();
    hit.gain.setValueAtTime(0, at); hit.gain.linearRampToValueAtTime(loud, at + 0.008); hit.gain.exponentialRampToValueAtTime(0.0005, at + length);
    hit.connect(place(pan));
    for (const [times, level] of partials) {
      const tone = ctx.createOscillator(), gain = ctx.createGain();
      tone.frequency.value = hz * times; gain.gain.value = level;
      tone.connect(gain).connect(hit); tone.start(at); tone.stop(at + length + 0.1);
    }
  };
  harp.forEach(([hz, at, loud = 0.16], i) => strike(hz, at, loud, -0.5 + (i % 9) / 8, 2.6, [[1, 1], [2, 0.25], [3, 0.08]]));
  bells.forEach(([hz, at, loud]) => strike(hz, at, loud, 0, 6, [[0.5, 0.7], [1, 1], [1.19, 0.5], [1.5, 0.35], [2, 0.6], [2.74, 0.25], [4.1, 0.12]]));

  return ctx.startRendering().then((buffer) => {
    const sides = [buffer.getChannelData(0), buffer.getChannelData(1)];
    let peak = 0;
    for (const d of sides) for (const v of d) peak = Math.max(peak, Math.abs(v));
    if (peak) for (const d of sides) for (let i = 0; i < d.length; i++) d[i] *= 0.7 / peak;
    return buffer;
  });
}

const D_MAJOR = [293.66, 369.99, 440, 587.33, 739.99, 880, 1174.66, 1479.98, 1760];

/** The vision of the hill. */
const heaven = (rate) => compose(rate, 10, {
  chords: [[[146.83, 220, 293.66, 369.99, 440, 587.33], 0, 2.2, 5.5, 8.5]],
  harp: D_MAJOR.map((hz, i) => [hz, 0.25 + i * 0.27]), end: 7.5,
});

/** The blessing: a church bell, the choir rising on an "amen" and a harp running up to the sky. */
const miracle = (rate) => compose(rate, 13, {
  chords: [
    [[98, 196, 246.94, 293.66, 392, 493.88, 587.33], 0.4, 2.2, 3, 4.2],
    [[73.42, 146.83, 220, 293.66, 369.99, 440, 587.33, 739.99, 880], 3, 4.3, 8.6, 12],
  ],
  harp: [
    ...[392, 493.88, 587.33, 783.99, 987.77, 1174.66, 1567.98].map((hz, i) => [hz, 0.7 + i * 0.13]),
    ...D_MAJOR.concat(2349.32).map((hz, i) => [hz, 3.3 + i * 0.12]),
    ...[1760, 2349.32, 1479.98, 2959.96, 1760, 2349.32, 3520, 2959.96].map((hz, i) => [hz, 5.2 + i * 0.46, 0.07]),
  ],
  bells: [[293.66, 0.05, 0.2], [440, 3.2, 0.24], [587.33, 6.2, 0.14]], end: 10,
});

const clampPan = (v) => Math.max(-1, Math.min(1, v || 0));

async function play({ id, name, volume, pan, loop, rate }) {
  ensureAudio();
  if (audio.state === 'suspended') audio.resume();
  const entry = { volume, pan, rate, stopped: false };
  playing.set(id, entry);
  const buffer = await buffers[name];
  if (!buffer || entry.stopped) return playing.delete(id);
  const source = audio.createBufferSource(), gain = audio.createGain(), panner = audio.createStereoPanner();
  source.buffer = buffer; source.loop = !!loop; source.playbackRate.value = entry.rate || 1;
  gain.gain.value = entry.volume; panner.pan.value = clampPan(entry.pan);
  source.connect(gain).connect(panner).connect(audio.limit);
  source.onended = () => playing.delete(id);
  source.start();
  Object.assign(entry, { source, gain, panner });
}

function update({ id, volume, pan, rate }) {
  const entry = playing.get(id);
  if (!entry) return;
  if (volume !== undefined) entry.volume = volume;
  if (pan !== undefined) entry.pan = pan;
  if (rate !== undefined) entry.rate = rate;
  if (!entry.source) return;
  const now = audio.currentTime;
  if (volume !== undefined) entry.gain.gain.setTargetAtTime(volume, now, 0.06);
  if (pan !== undefined) entry.panner.pan.setTargetAtTime(clampPan(pan), now, 0.06);
  if (rate !== undefined) entry.source.playbackRate.setTargetAtTime(rate, now, 0.4);
}

function stop({ id, fade }) {
  const entry = playing.get(id);
  if (!entry) return;
  entry.stopped = true;
  if (!entry.source) return playing.delete(id);
  const seconds = (fade || 0) / 1000;
  entry.gain.gain.cancelScheduledValues(audio.currentTime);
  entry.gain.gain.setTargetAtTime(0, audio.currentTime, Math.max(0.01, seconds / 4));
  entry.source.stop(audio.currentTime + seconds + 0.05);
}

/* --------------------------------------------------------------- screen */
const FLASH = {
  scare: ['radial-gradient(circle, rgba(255,255,255,.95), rgba(150,0,0,.55))', 260],
  hurt: ['radial-gradient(ellipse, transparent 35%, rgba(150,8,8,.8))', 520],
  cold: ['radial-gradient(ellipse, rgba(190,220,255,.35), rgba(90,140,210,.75))', 900],
  black: ['#000', 420],
};
function flash({ kind, strength }) {
  const [background, ms] = FLASH[kind] || FLASH.scare, el = $('flash');
  el.style.background = background;
  el.animate([{ opacity: Math.min(1, strength) }, { opacity: 0 }], { duration: ms, easing: 'ease-in' });
}

let glowing;
function glow({ ms }) {
  const from = getComputedStyle($('glow')).opacity;
  glowing?.cancel();
  if (!ms) { glowing = $('glow').animate([{ opacity: from }, { opacity: 0 }], { duration: 900 }); return; }
  glowing = $('glow').animate([{ opacity: 0 }, { opacity: 1, offset: 0.18 }, { opacity: 0.8, offset: 0.5 }, { opacity: 1, offset: 0.78 }, { opacity: 0 }], { duration: ms, easing: 'ease-in-out' });
}

/* ---------------------------------------------------------------- panel */
let data = null, page = 'overview', draft = null, dirty = false, timer = null;
const TIERS = ['common', 'uncommon', 'rare', 'legendary'];
const copy = (v) => JSON.parse(JSON.stringify(v));

function el(tag, props = {}, ...children) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(props)) {
    if (value === undefined || value === null) continue;
    if (key.startsWith('on')) node.addEventListener(key.slice(2), value);
    else if (key === 'class') node.className = value;
    else if (key in node && key !== 'role') node[key] = value;
    else node.setAttribute(key, value);
  }
  node.append(...children.flat().filter((c) => c !== null && c !== undefined && c !== false));
  return node;
}

async function post(name, body = {}) {
  const response = await fetch(`https://${RESOURCE}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  return response.json();
}

async function request(name, ...args) {
  try {
    const result = await post('request', { name, args });
    if (result.error) toast(result.message || result.error, true);
    return result;
  } catch { toast('No reply from the server. Try again.', true); return { error: true }; }
}

let toastTimer;
function toast(text, error) {
  const box = $('toast');
  box.textContent = text; box.className = error ? 'error' : ''; box.hidden = false;
  clearTimeout(toastTimer); toastTimer = setTimeout(() => { box.hidden = true; }, error ? 6000 : 2500);
}

function setDirty(value) { dirty = value; $('savebar').hidden = !value; $('saveText').textContent = 'Unsaved changes'; }

function number(value, { min = 0, max = 100, step = 1 }, onchange) {
  return el('input', { type: 'number', value, min, max, step, onchange: (e) => {
    let v = parseFloat(e.target.value);
    if (Number.isNaN(v)) v = value;
    v = Math.min(max, Math.max(min, v));
    if (step >= 1) v = Math.round(v);
    e.target.value = v; onchange(v);
  } });
}

function toggle(value, label, onchange) {
  const button = el('button', { class: 'switch', role: 'switch', 'aria-checked': String(value), 'aria-label': label, onclick: () => {
    value = !value; button.setAttribute('aria-checked', String(value)); onchange(value);
  } });
  return button;
}

/* Text box with a filtered list. `free` choices are ox_inventory items; otherwise a fixed set of options. */
function picker(value, options, onpick, { search = true, placeholder = '' } = {}) {
  const labelOf = (v) => (search ? v : (options.find((o) => o.value === v) || {}).label || v);
  const wrap = el('div', { class: 'pick' });
  const input = el('input', { type: 'text', value: labelOf(value), placeholder, readOnly: !search, spellcheck: false });
  let menu = null, active = 0;
  const shut = () => { if (menu) { menu.remove(); menu = null; } };
  const choose = (v) => { value = v; input.value = labelOf(v); shut(); onpick(v); };
  const draw = () => {
    shut();
    const q = search ? input.value.trim().toLowerCase() : '';
    const found = options.filter((o) => !q || o.value.toLowerCase().includes(q) || o.label.toLowerCase().includes(q)).slice(0, 60);
    active = Math.min(active, Math.max(0, found.length - 1));
    menu = el('div', { class: 'menu' }, found.length ? found.map((o, i) => el('button', { type: 'button', class: i === active ? 'on' : '', tabIndex: -1, onmousedown: (e) => { e.preventDefault(); choose(o.value); } }, o.label, search && o.label !== o.value ? el('small', {}, o.value) : null)) : el('p', {}, 'No item matches.'));
    menu.found = found;
    if (window.innerHeight - input.getBoundingClientRect().bottom < 320) menu.classList.add('up');
    wrap.append(menu);
  };
  input.addEventListener('focus', () => { if (search) input.select(); active = 0; const keep = input.value; if (search) input.value = ''; draw(); input.value = keep; if (search) input.select(); });
  input.addEventListener('input', () => { active = 0; draw(); });
  input.addEventListener('keydown', (e) => {
    if (!menu) return;
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); active += e.key === 'ArrowDown' ? 1 : -1; active = Math.max(0, Math.min(menu.found.length - 1, active)); [...menu.children].forEach((c, i) => c.classList.toggle('on', i === active)); menu.children[active]?.scrollIntoView({ block: 'nearest' }); }
    else if (e.key === 'Enter' && menu.found[active]) { choose(menu.found[active].value); input.blur(); }
  });
  input.addEventListener('blur', () => { shut(); if (!search) return; const v = input.value.trim(); if (v !== value) { value = v; onpick(v); } });
  wrap.append(input);
  return wrap;
}

function control(field, values) {
  const set = (v) => { values[field.key] = v; setDirty(true); };
  const value = values[field.key];
  if (field.type === 'bool') return [toggle(value, field.label, set)];
  if (field.type === 'select') return [picker(value, field.options, set, { search: false })];
  if (field.type === 'item') return [picker(value, data.items.map((i) => ({ value: i.name, label: i.label })), set, { placeholder: 'None' })];
  const step = field.step || 1;
  const fill = (v) => `${((v - field.min) / (field.max - field.min)) * 100}%`;
  const range = el('input', { type: 'range', min: field.min, max: field.max, step, 'aria-label': field.label, oninput: (e) => { const v = +e.target.value; box.value = v; range.style.setProperty('--fill', fill(v)); set(v); } });
  range.value = value; range.style.setProperty('--fill', fill(value));
  const box = number(value, { min: field.min, max: field.max, step }, (v) => { range.value = v; range.style.setProperty('--fill', fill(v)); set(v); });
  box.setAttribute('aria-label', field.label);
  return [range, box, el('span', { class: 'unit' }, field.unit || '')];
}

function fields(section, values) {
  const out = []; let group;
  for (const field of section.fields) {
    if (field.group && field.group !== group) { group = field.group; out.push(el('h3', {}, group)); }
    out.push(el('div', { class: 'row' }, el('div', {}, el('label', {}, field.label), field.help ? el('small', {}, field.help) : null), el('div', { class: 'control' }, control(field, values))));
  }
  return out;
}

const LEAD = {
  difficulty: 'How hard the digging skill test is. Pick a level or set your own, then save.',
  general: 'Tools, timing and limits. Changes apply to everyone as soon as you save.',
  police: 'What it takes for officers to hear about it. Only one roll per step, so these add up over a grave.',
  scares: 'Weights are relative: a scare with weight 30 is three times as likely as one with weight 10.',
  mind: 'Each grave leaves some of its dread behind as torment. Too much torment and the character starts hallucinating until they take antipsychotics.',
  immersion: 'How much of the show players get.',
};

const LEVELS = [
  ['Easy', { sweetSpot: 17, sweeps: 1, hits: 1, penalty: 0 }],
  ['Medium', { sweetSpot: 13, sweeps: 1.5, hits: 1, penalty: 0 }],
  ['Hard', { sweetSpot: 9, sweeps: 2, hits: 2, penalty: 1 }],
  ['Brutal', { sweetSpot: 6, sweeps: 3, hits: 3, penalty: 2 }],
];

const PREVIEWS = [['jumpscare', 'Jump scare'], ['zombies', 'The dead rise'], ['ghost', 'Ghost hunt'], ['blackout', 'Pulled under'], ['actor', 'Vinewood Zombie'], ['whisper', 'Whisper'], ['knock', 'Knocking'], ['steps', 'Footsteps'], ['apparition', 'Apparition'], ['crows', 'Crows'], ['light', 'Lantern dies'], ['double', 'Your double'], ['mourners', 'The mourners'], ['warp', 'Warped vision'], ['passenger', 'Passenger (in a car)'], ['haunt', 'Followed home']];

const pages = {
  overview: { label: 'Overview', render() {
    const o = data.overview, active = o.active;
    return [
      el('h2', {}, 'Overview'),
      el('div', { class: 'stats' }, [[active.length, active.length === 1 ? 'grave being robbed' : 'graves being robbed'], [o.resting, 'graves on cooldown'], [data.police, 'police on duty']].map(([n, t]) => el('div', {}, el('b', {}, String(n)), el('span', {}, t)))),
      active.length ? el('table', { class: 'live' }, el('tr', {}, ['Player', 'Cemetery', 'Step', 'Searches', 'Bad scoops'].map((h) => el('th', {}, h))),
        active.map((s) => el('tr', {}, [`${s.name} (${s.source})`, s.place, { scoop: 'Digging', open: 'At the coffin', search: 'Searching' }[s.stage], s.searches, s.noise].map((v) => el('td', {}, String(v)))))) : el('p', { class: 'lead' }, 'Nobody is digging right now.'),
      el('div', { class: 'tools' }, el('button', { class: 'quiet', onclick: refresh }, 'Refresh'),
        el('button', { class: 'quiet', onclick: async () => { const r = await request('resetCooldowns'); if (!r.error) { toast('All cooldowns cleared'); refresh(); } } }, 'Clear all cooldowns')),
    ];
  } },
  general: section('general'),
  loot: { label: 'Loot', init() { draft = { loot: copy(data.loot), lootRules: copy(data.settings.lootRules) }; }, async save() {
    const known = new Set(data.items.map((i) => i.name));
    const bad = draft.loot.find((r) => !known.has(r.item));
    if (bad) { toast(bad.item ? `ox_inventory has no item called "${bad.item}".` : 'Choose an item for every row.', true); return false; }
    const rules = await request('saveSection', 'lootRules', draft.lootRules);
    const loot = rules.error ? rules : await request('saveLoot', draft.loot);
    if (loot.error) return false;
    data.settings.lootRules = rules.values; data.loot = loot.loot; return true;
  }, render: renderLoot },
  difficulty: section('difficulty', () => [el('h3', {}, 'Set a level'), el('div', { class: 'tools' }, LEVELS.map(([label, values]) => el('button', { class: 'quiet', onclick: () => { Object.assign(draft, values); setDirty(true); draw(); } }, label)))]),
  police: section('police'),
  scares: section('scares', () => [el('h3', {}, 'Try one on yourself'), el('p', { class: 'lead' }, 'Closes this panel and plays the scare with the last saved settings. Only you will see it.'),
    el('div', { class: 'tools' }, PREVIEWS.map(([name, label]) => el('button', { class: 'quiet', onclick: () => post('preview', { name }) }, label)))]),
  mind: section('mind', renderMind),
  cemeteries: { label: 'Cemeteries', render: renderCemeteries },
  immersion: section('immersion'),
};

function section(id, extra) {
  return {
    get label() { return data.schema.find((s) => s.id === id).label; },
    init() { draft = copy(data.settings[id]); },
    async save() {
      const result = await request('saveSection', id, draft);
      if (result.error) return false;
      data.settings[id] = result.values;
      if (result.rejected && result.rejected.length) { toast(`Not saved, check the value: ${result.rejected.join(', ')}`, true); return 'partial'; }
      return true;
    },
    render() { const s = data.schema.find((x) => x.id === id); return [el('h2', {}, s.label), el('p', { class: 'lead' }, LEAD[id]), ...fields(s, draft), ...(extra ? extra() : [])]; },
  };
}

function renderLoot() {
  const items = data.items.map((i) => ({ value: i.name, label: i.label })), known = new Set(data.items.map((i) => i.name));
  const odds = [];
  const refreshOdds = () => {
    const total = draft.loot.reduce((sum, r) => sum + (known.has(r.item) ? r.weight : 0), 0);
    draft.loot.forEach((r, i) => { const p = total ? (r.weight / total) * 100 : 0; odds[i].textContent = known.has(r.item) ? `${p < 1 && p > 0 ? p.toFixed(2) : p.toFixed(1)}%` : 'missing'; });
  };
  const rows = draft.loot.map((row, i) => {
    const image = el('img', { alt: '', src: `nui://ox_inventory/web/images/${row.item}.png`, onerror: (e) => { e.target.style.visibility = 'hidden'; } });
    odds[i] = el('td', { class: 'odds' });
    const tier = el('div', { class: 'tier' }, TIERS.map((t) => el('button', { 'data-t': t, 'aria-pressed': String(row.tier === t), onclick: (e) => { row.tier = t; setDirty(true); [...e.target.parentNode.children].forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.t === t))); } }, t[0].toUpperCase() + t.slice(1))));
    const line = el('tr', { class: known.has(row.item) ? '' : 'bad' },
      el('td', { class: 'img' }, image),
      el('td', {}, picker(row.item, items, (v) => { row.item = v; image.style.visibility = ''; image.src = `nui://ox_inventory/web/images/${v}.png`; line.className = known.has(v) ? '' : 'bad'; setDirty(true); refreshOdds(); }, { placeholder: 'Search items' })),
      el('td', {}, number(row.min, { min: 1, max: 100000 }, (v) => { row.min = v; setDirty(true); })),
      el('td', {}, number(row.max, { min: 1, max: 100000 }, (v) => { row.max = v; setDirty(true); })),
      el('td', {}, number(row.weight, { min: 0, max: 1000, step: 0.1 }, (v) => { row.weight = v; setDirty(true); refreshOdds(); })),
      odds[i], el('td', {}, tier),
      el('td', {}, el('button', { class: 'danger', 'aria-label': `Remove ${row.item}`, onclick: () => { draft.loot.splice(i, 1); setDirty(true); draw(); } }, 'Remove')));
    return line;
  });
  refreshOdds();
  return [
    el('h2', {}, 'Loot'),
    el('p', { class: 'lead' }, 'A higher weight means a more common find. The chance shown is for one find on the first search; the greed bonus raises rare and legendary items on later searches.'),
    el('table', { class: 'loot' }, el('tr', {}, ['', 'Item', 'Min', 'Max', 'Weight', 'Chance', 'Tier', ''].map((h) => el('th', { class: h === 'Chance' ? 'n' : '' }, h))), rows),
    el('div', { class: 'tools' }, el('button', { class: 'quiet', onclick: () => { draft.loot.push({ item: '', min: 1, max: 1, weight: 5, tier: 'common' }); setDirty(true); draw(); $('page').scrollTop = 1e6; } }, 'Add item')),
    el('h3', {}, 'Rules'), ...fields(data.schema.find((s) => s.id === 'lootRules'), draft.lootRules),
  ];
}

function renderMind() {
  const id = el('input', { type: 'number', min: 1, step: 1, placeholder: 'ID', 'aria-label': 'Player ID' });
  const result = el('p', { class: 'lead' }, 'Enter a server ID to check, cure or afflict one player.');
  const run = async (action) => {
    const target = parseInt(id.value, 10);
    if (!(target > 0)) return toast('Enter a player ID.', true);
    const r = await request('mind', target, action);
    if (!r.error) result.textContent = `${r.name}: ${r.torment} torment, ${r.afflicted ? 'hallucinating' : 'not hallucinating'}.`;
  };
  return [el('h3', {}, 'One player'), result, el('div', { class: 'tools' }, id,
    [['check', 'Check'], ['cure', 'Cure fully'], ['afflict', 'Start hallucinations']].map(([a, label]) => el('button', { class: 'quiet', onclick: () => run(a) }, label)))];
}

function renderCemeteries() {
  const apply = (r) => { if (!r.error) { data.cemeteries = r.cemeteries; draw(); } };
  const name = el('input', { type: 'text', maxLength: 40, placeholder: 'Name', 'aria-label': 'Name' });
  let radius = 40;
  return [
    el('h2', {}, 'Cemeteries'),
    el('p', { class: 'lead' }, 'Inside a cemetery, players can rob any headstone the script recognises, plus every grave you save. For custom maps, save graves by hand or place new headstones.'),
    el('div', { class: 'tools' }, el('button', { class: 'primary', onclick: () => post('place') }, 'Place and mark graves')),
    data.cemeteries.map((c) => {
      const edit = async (changes) => apply(await request('editCemetery', c.id, changes));
      let armed = false;
      return el('div', { class: 'cemetery' },
        el('div', {}, el('input', { type: 'text', value: c.label, maxLength: 40, 'aria-label': 'Cemetery name', onchange: (e) => edit({ label: e.target.value }) }),
          el('p', { class: 'facts' }, `${c.x.toFixed(1)}, ${c.y.toFixed(1)}, ${c.z.toFixed(1)}. ${data.graveCounts[c.id] || 0} saved graves.`)),
        el('button', { class: 'danger', onclick: async (e) => { if (!armed) { armed = true; e.target.textContent = 'Delete it and its graves?'; return; } apply(await request('deleteCemetery', c.id)); } }, 'Delete'),
        el('div', { class: 'opts' },
          el('div', { class: 'opt' }, toggle(c.enabled, 'Open', (v) => edit({ enabled: v })), 'Open'),
          el('div', { class: 'opt' }, toggle(c.locked, 'Saved graves only', (v) => edit({ locked: v })), 'Saved graves only'),
          el('div', { class: 'opt' }, 'Radius', number(c.radius, { min: 5, max: 400 }, (v) => edit({ radius: v })), 'm')));
    }),
    el('h3', {}, 'New cemetery where you are standing'),
    el('div', { class: 'tools' }, name, 'Radius', number(radius, { min: 5, max: 400 }, (v) => { radius = v; }), 'm',
      el('button', { class: 'quiet', onclick: async () => { if (!name.value.trim()) return toast('Give the cemetery a name.', true); apply(await request('addCemetery', name.value, radius)); } }, 'Add cemetery')),
  ];
}

function draw() {
  $('nav').replaceChildren(...Object.keys(pages).map((id) => el('button', { 'aria-current': String(id === page), onclick: () => go(id) }, pages[id].label)));
  $('status').textContent = data.settings.general.enabled ? 'Open for business' : 'Switched off';
  $('page').replaceChildren(...pages[page].render().flat());
}

function go(id) {
  if (dirty && id !== page) { $('saveText').textContent = 'Save or discard your changes before leaving this page.'; return; }
  page = id; draft = null; pages[id].init?.(); setDirty(false); draw(); $('page').scrollTop = 0;
}

async function refresh() { const r = await request('refresh'); if (!r.error) { Object.assign(data, r); if (!dirty) { pages[page].init?.(); draw(); } } }

$('save').onclick = async () => {
  $('save').disabled = true;
  const result = await pages[page].save();
  $('save').disabled = false;
  if (!result) return;
  pages[page].init(); setDirty(false); draw();
  if (result === true) toast('Saved');
};
$('discard').onclick = () => { pages[page].init(); setDirty(false); draw(); };
$('close').onclick = () => post('close');
window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !$('panel').hidden) post('close'); });

// The keepsake card. A photo saved as web/card/chris.jpg or chris.png is used; otherwise the drawing of his bench.
const PHOTOS = ['card/chris.jpg', 'card/chris.png', 'card/bench.svg'];
function showCard({ card }) {
  $('keepsake').hidden = !card;
  if (!card) return;
  $('card').classList.remove('turned');
  $('cardName').textContent = $('cardBackName').textContent = card.name;
  $('cardRole').textContent = card.role;
  $('cardMemory').textContent = card.memory;
  $('cardHint').textContent = card.hint;
  $('cardText').replaceChildren(...card.text.split('\n').map((line) => el('span', {}, line)));
  let next = 0;
  $('cardPhoto').onerror = () => { if (next < PHOTOS.length) $('cardPhoto').src = PHOTOS[next++]; };
  $('cardPhoto').onerror();
  $('card').focus({ preventScroll: true });
}
$('card').onclick = () => $('card').classList.toggle('turned');
$('keepsake').onclick = (e) => { if (e.target === $('keepsake')) post('closeCard'); };
window.addEventListener('keydown', (e) => { if (!$('keepsake').hidden && (e.key === 'Escape' || e.key === 'Backspace')) post('closeCard'); });

let captionTimer;
function caption({ text, ms }) {
  clearTimeout(captionTimer);
  if (text) { $('caption').textContent = text; captionTimer = setTimeout(caption, ms, {}); }
  $('caption').classList.toggle('on', !!text);
}

// The wallet. Everything in it is a button; a thing that is taken out is held up to be read.
const things = [...document.querySelectorAll('#wallet .thing')];
let purse = null, holding = -1;
function hold(index) {
  holding = index;
  const item = purse.items[index];
  $('held').hidden = !item;
  things.forEach((thing, i) => thing.classList.toggle('out', i === index));
  $('walletHint').textContent = !$('leather').classList.contains('open') ? purse.openHint : purse.itemHint;
  if (!item) return;
  things[index].classList.add('seen');
  $('sheet').className = ['pass', 'list', 'print', 'memory'][index];
  $('sheetName').textContent = item.name;
  $('sheetText').textContent = item.text;
  if (!matchMedia('(prefers-reduced-motion: reduce)').matches) $('sheet').animate([{ transform: 'translateY(60px) scale(.7) rotate(-4deg)', opacity: 0 }, { transform: 'none', opacity: 1 }], { duration: 260, easing: 'ease-out' });
}
const turn = (by) => hold((holding + by + purse.items.length) % purse.items.length);
function showWallet({ wallet }) {
  $('wallet').hidden = !wallet;
  purse = wallet || null;
  if (!wallet) return;
  $('leather').classList.remove('open');
  things.forEach((thing, i) => { thing.classList.remove('seen'); thing.hidden = !wallet.items[i]; thing.setAttribute('aria-label', wallet.items[i]?.name || ''); thing.title = wallet.items[i]?.name || ''; });
  $('walletTitle').textContent = wallet.title;
  $('walletRest').textContent = wallet.rest;
  $('walletClose').textContent = wallet.close;
  hold(-1);
}
$('cover').onclick = () => { $('leather').classList.add('open'); hold(-1); };
things.forEach((thing, i) => { thing.onclick = () => hold(i); });
$('before').onclick = () => turn(-1);
$('after').onclick = () => turn(1);
$('held').onclick = (e) => { if (e.target === $('held') || $('sheet').contains(e.target)) hold(-1); };
$('walletClose').onclick = () => post('closeWallet');
window.addEventListener('keydown', (e) => {
  if (!purse) return;
  if (e.key === 'Escape' || e.key === 'Backspace') { if (holding >= 0) hold(-1); else post('closeWallet'); }
  else if (holding >= 0 && e.key === 'ArrowRight') turn(1);
  else if (holding >= 0 && e.key === 'ArrowLeft') turn(-1);
});

const actions = {
  play, update, stop, flash, glow, caption, wallet: showWallet, card: showCard,
  dread: ({ value }) => { $('vignette').style.opacity = value * 0.9; },
  open: (m) => {
    data = m.data;
    // an empty Lua table arrives as an object or an array depending on its shape
    for (const key of ['loot', 'cemeteries', 'items']) data[key] = Array.isArray(data[key]) ? data[key] : Object.values(data[key] || {});
    data.graveCounts = data.graveCounts || {};
    $('panel').hidden = false; dirty = false; go(page);
    clearInterval(timer); timer = setInterval(() => { if (page === 'overview') refresh(); }, 10000);
  },
  close: () => { $('panel').hidden = true; clearInterval(timer); setDirty(false); },
};
window.addEventListener('message', ({ data: m }) => { if (m && actions[m.action]) actions[m.action](m); });
ensureAudio();
