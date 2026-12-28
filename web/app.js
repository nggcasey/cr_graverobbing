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
  FLIES.forEach((fly, i) => { buffers[`fly_${i + 1}`] = Promise.resolve(buzz(audio, fly)); });
  for (const name of SOUNDS) {
    buffers[name] = fetch(`sounds/${name}.ogg`).then((r) => r.arrayBuffer()).then((b) => audio.decodeAudioData(b)).catch(() => null);
  }
}

/* wing beats a second, seconds, where in the pass it is closest, how much it zigzags, whether it stops dead because it landed */
const FLIES = [[182, 1.1, 0.45, 0.05, false], [214, 0.7, 0.5, 0.03, false], [168, 1.5, 0.6, 0.08, false], [198, 0.9, 0.8, 0.06, true], [236, 0.5, 0.4, 0.04, false]];

/** One fly passing by. Two wing strokes per beat, never quite the same, through a small body that rings around 700 Hz. */
function buzz(ctx, [beats, seconds, closest, zigzag, lands]) {
  const rate = 24000, size = Math.floor(rate * seconds), buffer = ctx.createBuffer(1, size, rate), out = buffer.getChannelData(0);
  const ring = 2 * Math.cos((2 * Math.PI * 700) / rate) * 0.93, damp = 0.93 ** 2;
  let phase = 0, wander = 0, stroke = 1, y1 = 0, y2 = 0, last = 0, peak = 0;
  for (let i = 0; i < size; i++) {
    const t = i / size, past = (t - closest) * 6;
    wander += (Math.random() - 0.5) * 0.004 - wander * 0.0006;
    // higher while it comes closer, lower once it is past
    const hz = beats * (1 - 0.05 * Math.tanh(past) + zigzag * Math.sin(2 * Math.PI * (2.3 * t * seconds + beats)) + wander);
    phase += hz / rate;
    if (phase >= 1) { phase -= 1; stroke = 0.85 + Math.random() * 0.3; }
    const down = Math.exp(-(((phase - 0.25) / 0.09) ** 2)), up = 0.6 * Math.exp(-(((phase - 0.72) / 0.11) ** 2));
    const wing = (down - up) * stroke + (Math.random() - 0.5) * 0.12 * (down + up);
    const y = wing + ring * y1 - damp * y2;
    y2 = y1; y1 = y;
    const edge = Math.min(1, t * 12, lands ? (1 - t) * 60 : (1 - t) * 6);
    const v = (y * 0.25 + wing * 0.6) * edge / (1 + past * past * 0.7);
    out[i] = v - last * 0.4; last = v; // takes the boom out of it
    peak = Math.max(peak, Math.abs(out[i]));
  }
  for (let i = 0; i < size; i++) out[i] *= 0.85 / peak;
  return buffer;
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
  guide: { label: 'Guide', render: renderGuide },
  brochure: { label: 'Brochure', render: renderBrochure },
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
  police: section('police', () => [el('h3', {}, 'Try it'), el('p', { class: 'lead' }, 'Sends a call from where you stand to every officer on duty, through the saved dispatch system.'),
    el('div', { class: 'tools' }, el('button', { class: 'quiet', onclick: async () => {
      const r = await request('testAlert');
      if (!r.error) toast(r.officers ? `Sent through ${dispatchName(r.via)}. Officers on duty: ${r.officers}.` : `Handed to ${dispatchName(r.via)}, but nobody is on duty as police to see it.`, !r.officers);
    } }, 'Send a test call'))], () => {
    const [ok, text] = dispatchCheck();
    return ok ? [] : [el('ul', { class: 'checks' }, el('li', { class: 'todo' }, el('b', {}, 'To do'), el('span', {}, text)))];
  }),
  scares: section('scares', () => [el('h3', {}, 'Try one on yourself'), el('p', { class: 'lead' }, 'Closes this panel and plays the scare with the last saved settings. Only you will see it.'),
    el('div', { class: 'tools' }, PREVIEWS.map(([name, label]) => el('button', { class: 'quiet', onclick: () => post('preview', { name }) }, label)))]),
  mind: section('mind', renderMind),
  cemeteries: { label: 'Cemeteries', render: renderCemeteries },
  immersion: section('immersion', undefined, () => {
    const [ok, text] = galleryCheck();
    return ok !== false ? [] : [el('ul', { class: 'checks' }, el('li', { class: 'todo' }, el('b', {}, 'To do'), el('span', {}, text)))];
  }),
  showcase: { label: 'Showcase', render: renderShowcase },
};

const dispatchName = (value) => data.schema.find((s) => s.id === 'police').fields.find((f) => f.key === 'dispatch').options.find((o) => o.value === value).label.split(',')[0];

/* Whether the police have a working dispatch system, for the Police page and the guide. */
function dispatchCheck() {
  const { choice, problem, found } = data.dispatch;
  if (!problem) return [true, `Police calls go through: ${dispatchName(choice)}.`];
  const seen = found.length ? ` Running on this server: ${found.join(', ')}.` : '';
  return [false, `${problem === 'choose' ? 'Choose a dispatch system on the Police page.' : `${choice} is chosen but not running. Start it, or choose another on the Police page.`}${seen} Until then officers get the built-in alert.`];
}

/* Whether selfies can be saved to phones. Null when there is nothing to do or to check. */
function galleryCheck() {
  const { choice, via, problem } = data.gallery;
  if (choice === 'off') return [null, 'Selfies are not saved to phones. That is under Immersion.'];
  if (problem === 'none') return [null, 'Selfies are not saved, because no phone script it knows is running. For another phone, see Immersion and customGallery in config/server.lua.'];
  if (!problem) return [true, via === 'custom' ? 'Selfies go to customGallery in config/server.lua.' : `Selfies are saved to the gallery of ${via}.`];
  return [false, `Selfies are not saved to phones yet: ${{
    stopped: `${via} is chosen under Immersion but not running.`,
    camera: 'screenshot-basic or screencapture has to be running.',
    token: 'NPWD has no upload key. Fill in SCREENSHOT_BASIC_TOKEN in server.cfg. The camera of the phone needs it too.',
    key: 'set graverobbing_photo_key in server.cfg. README.md explains where to get one.',
  }[problem]}`];
}

function section(id, extra, before) {
  return {
    get label() { return data.schema.find((s) => s.id === id).label; },
    init() { draft = copy(data.settings[id]); },
    async save() {
      const result = await request('saveSection', id, draft);
      if (result.error) return false;
      data.settings[id] = result.values;
      if (id === 'police') await refresh();
      if (result.rejected && result.rejected.length) { toast(`Not saved, check the value: ${result.rejected.join(', ')}`, true); return 'partial'; }
      return true;
    },
    render() { const s = data.schema.find((x) => x.id === id); return [el('h2', {}, s.label), el('p', { class: 'lead' }, LEAD[id]), ...(before ? before() : []), ...fields(s, draft), ...(extra ? extra() : [])]; },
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

/** Films the showcase videos. Its options live on the admin's own computer, so they are not part of the settings. */
function renderShowcase() {
  const box = el('div', {});
  const ask = (action, more = {}) => post('showcase', { action, ...more });
  const film = (video, scene) => ask('film', { video, scene });
  const show = ({ videos, options, weather, grave }) => {
    const change = async (key, value) => { options[key] = value; await ask('options', { options }); toast('Saved'); };
    const row = (label, help, ...controls) => el('div', { class: 'row' }, el('div', {}, el('label', {}, label), help ? el('small', {}, help) : null), el('div', { class: 'control' }, controls));
    const words = (key, label, help) => row(label, help, el('input', { type: 'text', maxLength: 80, value: options[key], 'aria-label': label, onchange: (e) => change(key, e.target.value.trim()) }));
    const count = (key, label, help, limits) => row(label, help, number(options[key], limits, (v) => change(key, v)));
    const place = el('p', { class: 'lead' });
    const tellPlace = (known) => { place.textContent = known ? 'A grave is chosen. To use another, stand close to it, face it and choose it here.' : 'No grave is chosen yet. Stand close to a headstone with open ground in front of it, face it and choose it here.'; };
    tellPlace(grave);
    const retake = videos.map((video) => {
      let scene = 1;
      return el('div', { class: 'tools' }, el('div', { style: 'width: 300px' }, picker(1, video.scenes.map((name, i) => ({ value: i + 1, label: `${i + 1}. ${name}` })), (v) => { scene = v; }, { search: false })),
        el('button', { class: 'quiet', onclick: () => film(video.id, scene) }, `Film this scene (${video.name.toLowerCase()})`));
    });
    box.replaceChildren(
      el('h3', {}, 'The grave'), place,
      el('div', { class: 'tools' }, el('button', { class: 'quiet', onclick: async () => {
        const known = (await ask('grave')).grave;
        if (known) { tellPlace(true); toast('This grave will be used from now on'); } else toast('No headstone found. Stand close to one and face it.', true);
      } }, 'Use the grave in front of me')),
      el('h3', {}, 'The videos'),
      ...videos.map((video) => el('div', { class: 'row' }, el('div', {}, el('label', {}, video.name), el('small', {}, video.about)), el('div', { class: 'control' }, el('button', { class: 'primary', onclick: () => film(video.id) }, 'Film it')))),
      el('p', { class: 'lead', style: 'margin-top: 14px' }, 'This panel closes and a countdown tells you when to start recording, for example with OBS or Win + Alt + R. X stops early. Only you see it; to others you disappear until it is over.'),
      el('h3', {}, 'Film one scene again'), ...retake,
      el('h3', {}, 'Words on screen'),
      words('serverName', 'Server name', 'At the end of the players\' video. Leave empty to leave it out.'),
      words('playersOutro', 'Closing line', 'Under "What will you dig up?" in the players\' video.'),
      words('link', 'Link', 'At the end of the server owners\' video.'),
      el('h3', {}, 'The set'),
      row('Weather', null, picker(options.weather, weather.map((w) => ({ value: w, label: w[0] + w.slice(1).toLowerCase() })), (v) => change('weather', v), { search: false })),
      count('hour', 'Hour', 'From 0 to 23. The videos are lit for the night.', { min: 0, max: 23 }),
      count('extraLight', 'Extra light', '0 is only the lantern, 1 is normal, 3 is very bright.', { min: 0, max: 3, step: 0.1 }),
      count('volume', 'Volume', null, { min: 0, max: 100 }),
      count('countdown', 'Countdown', 'Seconds before it starts.', { min: 3, max: 20 }),
      row('Cut straight from scene to scene', 'In the server owners\' video. Switch it off for short fades if the picture sticks.', toggle(options.softCuts, 'Cut straight from scene to scene', (v) => change('softCuts', v))),
      el('div', { class: 'tools' }, el('button', { class: 'quiet', onclick: () => ask('look') }, 'Look at the robber')),
      el('p', { class: 'lead' }, 'His clothes and face are in config/showcase.lua.'),
    );
  };
  ask('info').then(show).catch(() => { box.replaceChildren(el('p', { class: 'lead' }, 'The showcase did not load. The F8 console says why.')); });
  return [el('h2', {}, 'Showcase'), el('p', { class: 'lead' }, 'Plays two directed videos of this script for you to record: one for server owners, with spoilers, and one for your players that gives nothing away.'), box];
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

/* "**bold**" becomes bold; everything stays plain text. */
const rich = (text) => text.split('**').map((part, i) => (i % 2 ? el('b', {}, part) : part));

/* The numbers come from the live settings, so the guide cannot go out of date. */
function renderGuide() {
  const { general: g, difficulty: d, scares: s, mind: m, police: p, immersion } = data.settings;
  const has = (name) => data.items.some((i) => i.name === name), on = (v, yes, no) => (v ? yes : no);
  const items = ['shovel', 'antipsychotics', 'silver_crucifix', 'chris_edwards_card', 'cemetery_brochure'].filter((name) => !has(name));
  const open = data.cemeteries.filter((c) => c.enabled).length;
  const checks = [
    [g.enabled, on(g.enabled, 'Grave robbing is switched on.', 'Grave robbing is switched off. Turn it on under General.')],
    [open > 0, on(open, `${open} ${open === 1 ? 'cemetery is' : 'cemeteries are'} open.`, 'No cemetery is open. Add or open one under Cemeteries.')],
    [!items.length, items.length ? `ox_inventory does not know: ${items.join(', ')}. Add them from install/items.lua and restart the server.` : 'ox_inventory knows all the items.'],
    dispatchCheck(),
    galleryCheck(),
    [data.chapel, on(data.chapel, 'The chapel door is set.', 'The chapel door is not set. Stand at it, facing it, and use /gravechapel. Until then the wallet is returned on open ground nearby.')],
    [null, `Players need a way to get ${g.shovelItem ? `the digging tool (${g.shovelItem}) and ` : ''}antipsychotics. This script does not sell anything, so add them to a shop, a pharmacy or the EMS armoury in ox_inventory yourself. Without the pills, only an admin, the reverend or an EMS script can stop hallucinations.`],
  ];
  const chapters = [
    ['How a robbery goes', [
      `**Start:** ${g.nightOnly ? `between ${g.nightStart}:00 and ${g.nightEnd}:00` : 'at any hour'}, look at a headstone with ox_target, or use the shovel while facing one.`,
      `**Dig:** ${g.scoops} clean scoops. Each needs ${d.hits} good ${d.hits === 1 ? 'hit' : 'hits'} with E.${d.penalty ? ` A miss makes noise and drops ${d.penalty} ${d.penalty === 1 ? 'scoop' : 'scoops'} of soil back into the hole.` : ' A miss makes noise.'}`,
      '**Open:** press E four times to smash the lid.',
      `**Search:** hold E, up to ${g.maxSearches} ${g.maxSearches === 1 ? 'time' : 'times'}. Every extra search has better loot, more dread and more chance of a witness.`,
      g.bodyEnabled ? '**The body:** G lifts it out, and G again checks underneath. Use ox_target on it to frisk it or take a selfie. Each one either pays or punishes, and a selfie can also end in a jump scare.' : '**The body** cannot be lifted out at the moment. That is under General.',
      `**Limits:** the same grave can be robbed again after ${g.graveCooldown} minutes. Once five graves within 4 m have been robbed, that patch rests too, except for graves you saved. ${g.hourlyLimit ? `Each player gets ${g.hourlyLimit} coffins an hour.` : 'There is no hourly limit.'} Restarting the script clears the grave cooldowns.`,
    ]],
    ['Secrets players should find out for themselves', [
      '**Zombies** run from a silver crucifix, which turns up in graves. Use it and face them until they fall apart. It can be held up at any time, but it only glows and works on zombies. Everyone else just sees somebody waving a crucifix.',
      '**Ghosts** cannot be shot. Hold a flashlight beam on them, or outrun them.',
      `**The Vinewood Zombie** sometimes climbs out and offers therapy for $20. ${s.w_actor ? `His weight among the big scares is ${s.w_actor}.` : 'His weight is 0, so he never appears.'}`,
      '**If they pay him,** they get a vision of the bench on the hill. A wallet is under it, and only they can see it.',
      `**If they return it** to the chapel, the reverend gives them $${g.walletMin} to $${g.walletMax}, a keepsake card and a blessing that cures everything.`,
      '**If they refuse him,** he insults them and hints at what they missed. If they attack or ignore him, he runs off.',
      'The brochure hints that there is more going on, but names none of this. Players read it with /brochure or as an item.',
    ]],
    ['Dread and hallucinations', [
      '**Dread** belongs to one grave. Noise, greed and disturbing the body raise it, and it makes scares more likely.',
      m.enabled ? `**Torment** is the ${m.gain}% of it that stays with the character. From ${m.threshold} torment, every grave risks hallucinations.` : '**Hallucinations are switched off** at the moment.',
      `**Hallucinations** come every ${m.everyMin} to ${m.everyMax} minutes, wherever the character is, and survive relogs and restarts.`,
      '**The cure** is one antipsychotic pill. The game tells the player so after every episode.',
      'You can check, cure or afflict one player at the bottom of the Hallucinations page.',
    ]],
    ['What other players can see', [
      '**Within 100 m:** the open grave, coffin, body, lantern and tools. The coffin comes into view at 60 m.',
      '**Within 60 m:** the Vinewood Zombie and the reverend, with their voices.',
      '**Only the robber:** zombies, ghosts, jump scares, hallucinations, the vision and the wallet. If somebody seems to be fighting thin air, that is working as intended.',
      'An opened grave stays visible for 10 minutes. Nothing shows inside instances (other routing buckets).',
    ]],
    ['Police', [
      p.minCops ? `At least ${p.minCops} police must be on duty before anyone can dig. There are ${data.police} now.` : 'No police need to be on duty.',
      `**Chances of being noticed:** ${p.startChance}% on starting, ${p.noiseChance}% per bad scoop, ${p.openChance}% on opening and ${p.greedChance}% per extra search, with at most ${p.maxAlerts} ${p.maxAlerts === 1 ? 'alert' : 'alerts'} per grave.`,
      `Officers are told after ${p.delay} seconds, and the location is blurred by ${p.offset} m.`,
      'Send a test call from the Police page to see whether your dispatch script picks it up. For a script that is not in the list, choose My own: config/server.lua explains what to fill in.',
    ]],
    ['Setting the mood', [
      '**Too hard or too easy?** Pick a level under Difficulty.',
      '**Too scary?** Lower the chances under Scares, or the jump scare volume and flash. You can try every scare on yourself there.',
      `**Too rich?** Lower the weights under Loot. The chances update as you type.`,
      `**Players dying?** Hauntings ${s.lethal ? 'can kill at the moment' : 'cannot kill at the moment'}. That is under Scares.`,
      `**Flies:** the buzzing around the bodies is ${immersion.flies ? `on, at ${immersion.fliesVolume}%` : 'off'}. That is under Immersion.`,
      `**Voices:** character voice lines are ${immersion.voices ? 'on' : 'off'}. That is under Immersion.`,
    ]],
    ['Adding a cemetery', [
      'Stand in the middle of it, then name it and set a radius at the bottom of the Cemeteries page.',
      'Headstones the script recognises work straight away. For others, choose Place and mark graves.',
      '**Saved graves only** limits a cemetery to the graves you marked.',
    ]],
    ['When something is wrong', [
      '**Nobody can dig:** check the hours, the police on duty, the cooldowns on the Overview page and that they have the digging tool.',
      '**Loot never appears:** the server console lists items ox_inventory does not know.',
      '**Zombies, bodies or the reverend are missing:** your anticheat may be blocking local peds. Allow this resource.',
      '**A player cannot stop hallucinating:** cure them on the Hallucinations page.',
      '**Games crash near open graves:** switch off the painted hole under Immersion and see if it stops.',
      '**After an update:** use refresh, then ensure cr_graverobbing. New items need a full server restart.',
    ]],
  ];
  return [
    el('h2', {}, 'Guide'),
    el('p', { class: 'lead' }, 'For admins only, because it is full of spoilers. Numbers are your saved settings. For players there is the brochure.'),
    el('ul', { class: 'checks' }, checks.map(([ok, text]) => el('li', { class: ok ? '' : 'todo' }, el('b', {}, ok ? 'Ready' : ok === null ? 'Up to you' : 'To do'), el('span', {}, text)))),
    el('div', { class: 'guide' }, chapters.map(([title, lines], i) => el('details', { open: i === 0 }, el('summary', {}, title), el('ul', {}, lines.map((line) => el('li', {}, rich(line))))))),
  ];
}

function renderBrochure() {
  const target = el('input', { type: 'number', min: 1, step: 1, placeholder: 'You', 'aria-label': 'Player ID, empty for yourself' });
  let amount = 1;
  const give = async () => {
    const id = target.value.trim() ? parseInt(target.value, 10) : null;
    const r = await request('brochure', amount, id);
    if (!r.error) toast(`${amount} ${amount === 1 ? 'brochure' : 'brochures'} given to ${r.name}`);
  };
  const known = data.items.some((i) => i.name === 'cemetery_brochure');
  const box = el('textarea', { class: 'copybox', readOnly: true, 'aria-label': 'Brochure text' });
  const parts = el('div', { class: 'tools' });
  const write = async (language) => {
    const [first, second] = await brochureText(language);
    box.value = `${first}\n\n${second}`;
    parts.replaceChildren(...[['Copy part 1', first], ['Copy part 2', second], ['Copy all of it', box.value]].map(([label, text]) => el('button', { class: 'quiet', onclick: () => toast(...(copyText(text) ? [`Copied, ${text.length} characters`] : ['Copying did not work. Select the text below and press Ctrl+C.', true])) }, label)));
  };
  write('en');
  return [
    el('h2', {}, 'Brochure'),
    el('p', { class: 'lead' }, 'A visitor guide to Hill Valley Cemetery for players. It hints at loot and surprises, says what the cemetery thinks of grave robbers, and spoils nothing.'),
    el('div', { class: 'tools' }, el('button', { class: 'primary', onclick: () => post('previewBrochure') }, 'Read it')),
    el('h3', {}, 'Hand some out'),
    el('p', { class: 'lead' }, known ? 'Players use it from their inventory to read it, and can pass it on. Leave the player ID empty to get them yourself.' : 'ox_inventory does not know the brochure yet. Add cemetery_brochure from install/items.lua and restart the server.'),
    el('div', { class: 'tools' }, 'Amount', number(amount, { min: 1, max: 50 }, (v) => { amount = v; }), 'Player ID', target, el('button', { class: 'quiet', disabled: !known, onclick: give }, 'Give')),
    el('h3', {}, 'Command'),
    el('div', { class: 'tools' }, toggle(data.settings.general.brochureCommand, 'Players can use /brochure', async (v) => { const r = await request('saveSection', 'general', { brochureCommand: v }); if (!r.error) { data.settings.general = r.values; toast('Saved'); } }), 'Players can read it with /brochure. Admins always can.'),
    el('h3', {}, 'Copy it for Discord'),
    el('p', { class: 'lead' }, 'Formatted for Discord. The whole text is too long for one normal message, so post the two parts one after the other. To post it as pictures instead, use the ones in the script folder under install/brochure.'),
    el('div', { class: 'tools' }, 'Language', el('div', { style: 'width: 210px' }, picker('en', LANGUAGES, write, { search: false }))),
    parts, box,
    el('p', { class: 'lead' }, 'In game, every player reads it in the language they chose. To change what it says, edit the brochure_ lines in locales.'),
  ];
}

const LANGUAGES = [['en', 'English'], ['de', 'Deutsch'], ['es', 'Español'], ['fr', 'Français'], ['it', 'Italiano'], ['pt-br', 'Português (Brasil)']].map(([value, label]) => ({ value, label }));

/** The brochure as two Discord messages, each within the 2000 characters Discord allows. */
async function brochureText(language) {
  const t = await (await fetch(`../locales/${language}.json`)).json();
  const panel = (i) => { const [title, ...lines] = t[`brochure_${i}`].split('\n'); return `## ${title}\n${lines.join('\n')}`; };
  return [
    [`# ${t.brochure_name}`, `**${t.brochure_place}**`, `*${t.brochure_tagline}*`, panel(1), panel(2), panel(3)].join('\n'),
    [panel(4), panel(5), panel(6), `-# ${t.brochure_small}`].join('\n'),
  ];
}

// the clipboard API is not available inside the game, so this goes the old way
function copyText(text) {
  const area = el('textarea', { value: text, style: 'position: fixed; opacity: 0' }), before = document.activeElement;
  $('panel').append(area); area.select();
  const ok = document.execCommand('copy');
  area.remove(); before?.focus?.({ preventScroll: true });
  return ok;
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

// The brochure: the cover, then the inside, then the back.
const ART = { grounds: 'grounds', plots: 'plots', rules: 'rules', crook: 'thief', fate: 'night', call: 'call' };
let leaflet = null, spread = 0;
function leaf(kind, text, { fine, motto } = {}) {
  const [title, ...lines] = text.split('\n');
  return el('section', { class: `leaf ${kind}` }, el('img', { src: `brochure/${ART[kind]}.svg`, alt: '' }), el('h2', {}, title), lines.map((line) => el('p', {}, rich(line))), fine ? el('p', { class: 'fine' }, fine) : null, motto ? el('p', { class: 'motto' }, motto) : null);
}
function unfold(to) {
  if (to < 0 || to > 2) return;
  const forward = to >= spread, [a, b, c, d, e, f] = leaflet.panels;
  spread = to;
  $('leaflet').replaceChildren(...[
    () => [el('section', { class: 'leaf cover' }, el('img', { src: 'brochure/cover.svg', alt: '' }), el('h2', {}, leaflet.name), el('p', { class: 'place' }, leaflet.place), el('p', { class: 'tagline' }, leaflet.tagline), el('p', { class: 'take' }, leaflet.take))],
    () => [leaf('grounds', a, { motto: leaflet.tagline }), leaf('plots', b), leaf('rules', c)],
    () => [leaf('crook', d), leaf('fate', e), leaf('call', f, { fine: leaflet.small })],
  ][to]());
  if (!matchMedia('(prefers-reduced-motion: reduce)').matches) $('leaflet').animate([{ transform: `perspective(1800px) rotateY(${forward ? 38 : -38}deg) scale(.94)`, opacity: 0.2 }, { transform: 'none', opacity: 1 }], { duration: 320, easing: 'ease-out' });
}
// as large as the screen allows, whatever its size
const fit = () => { $('leaflet').style.zoom = Math.min(innerHeight / 900, innerWidth / 1280); };
window.addEventListener('resize', fit);
function showBrochure({ brochure }) {
  $('brochure').hidden = !brochure;
  leaflet = brochure || null;
  if (!brochure) return;
  $('leafletHint').textContent = brochure.hint;
  fit();
  spread = 0; unfold(0);
}
// the left third goes back, the rest goes on; after the back it is folded up again
$('leaflet').onclick = (e) => {
  const box = $('leaflet').getBoundingClientRect();
  if (spread && e.clientX < box.left + box.width / 3) unfold(spread - 1); else unfold((spread + 1) % 3);
};
$('brochure').onclick = (e) => { if (e.target === $('brochure')) post('closeBrochure'); };
window.addEventListener('keydown', (e) => {
  if (!leaflet) return;
  if (e.key === 'Escape' || e.key === 'Backspace') post('closeBrochure');
  else if (e.key === 'ArrowRight') unfold(spread + 1);
  else if (e.key === 'ArrowLeft') unfold(spread - 1);
});

const actions = {
  play, update, stop, flash, glow, caption, wallet: showWallet, card: showCard, brochure: showBrochure,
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
