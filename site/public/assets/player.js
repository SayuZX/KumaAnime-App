// SPDX-License-Identifier: GPL-3.0-only | Adapted for Nova, 2026. See /licenses/NOTICE.txt.
const byId = id => document.getElementById(id);
const device = byId('np');
const hero = byId('hero');
const art = byId('np-art');
const play = byId('np-play');
const favorite = byId('favorite');
const seek = byId('seek');
const music = byId('music-screen');
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
const id = document.documentElement.lang === 'id';
const t = (en, indonesian) => id ? indonesian : en;
const songs = [
  ['Afterglow', 'Mira June', 64], ['Blue Horizon', 'Summer Club', 58],
  ['Paper Lanterns', 'Mira June', 47], ['Night Train', 'City Signals', 92],
  ['Better in Blue', 'Kite House', 31], ['Golden Hour', 'Orbit Lane', 75],
];
const covers = [art.querySelector('img')];
const favorites = new Set();
const palettes = new Map();
const clock = seconds => `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
let index = 0, position = songs[0][2], timer, swap, playing = !reduce.matches, visible = true;
let screen = 'music';
let selection = 0, navigation = 0;

// Sample once per image. Keep saturated hues separate from skin tones and shadows.
function palette(img) {
  const key = img.currentSrc || img.src;
  if (palettes.has(key)) return palettes.get(key);
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 32;
  const ctx = canvas.getContext('2d');
  if (!ctx) return [];
  ctx.drawImage(img, 0, 0, 32, 32);
  const pixels = ctx.getImageData(0, 0, 32, 32).data;
  const bins = new Map();
  for (let i = 0; i < pixels.length; i += 4) {
    const r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
    const bucket = (r >> 5) * 64 + (g >> 5) * 8 + (b >> 5);
    let bin = bins.get(bucket);
    if (!bin) bins.set(bucket, bin = {n: 0, r: 0, g: 0, b: 0});
    bin.n++;
    bin.r += r; bin.g += g; bin.b += b;
  }
  const colors = [...bins.values()].map(({n, r, g, b}) => {
    r /= n; g /= n; b /= n;
    const value = Math.max(r, g, b);
    const chroma = value - Math.min(r, g, b);
    return {r, g, b, value, weight: Math.sqrt(n) * (chroma + 7)};
  });
  const best = score => colors.reduce((a, b) => score(b) > score(a) ? b : a);
  const main = best(c => c.weight * Math.min(1, c.value / 140));
  const accent = best(c => c.weight * Math.hypot(c.r-main.r, c.g-main.g, c.b-main.b) * c.value);
  // Keep pale highlights from washing out the secondary light.
  for (const key of ['r','g','b']) accent[key] = Math.max(0, accent.value - (accent.value - accent[key]) * 1.8);
  const dark = best(c => c.weight * Math.exp(-Math.abs(c.value-86) / 45));
  const result = [main, accent, dark].map(({r, g, b, value}, i) => {
    const scale = Math.max(i === 0 ? 0.82 : 0.58, Math.min(1.45, [183, 212, 90][i] / Math.max(value, 1)));
    return `rgb(${Math.round(r*scale)} ${Math.round(g*scale)} ${Math.round(b*scale)})`;
  });
  palettes.set(key, result);
  return result;
}

function light(img) {
  const generation = ++selection;
  const update = () => {
    if (generation !== selection || !img.naturalWidth) return;
    palette(img).forEach((color, i) => hero.style.setProperty(`--c${i+1}`, color));
  };
  if (img.complete) update();
  else img.addEventListener('load', update, {once: true});
}

function paint() {
  byId('np-fill').style.width = `${position / 2}%`;
  seek.value = position;
  seek.setAttribute('aria-valuetext', `${clock(position)} / 3:20`);
  byId('np-now').textContent = clock(position);
  byId('np-left').textContent = `-${clock(200 - position)}`;
}

function cover(i) {
  if (!covers[i]) {
    const img = new Image(640, 640);
    img.alt = `${songs[i][0]} · ${songs[i][1]}`;
    img.decoding = 'async';
    img.src = `/img/cover-${i}.webp`;
    art.insertBefore(img, art.querySelector('.np-lights'));
    covers[i] = img;
  }
  return covers[i];
}

function change(direction) {
  index = (index + direction + songs.length) % songs.length;
  const [title, artist, start] = songs[index];
  const img = cover(index);
  light(img);
  const reveal = () => {
    if (img !== covers[index] || !img.naturalWidth) return;
    covers.forEach(el => el.classList.toggle('on', el === img));
  };
  if (img.complete) reveal();
  else img.addEventListener('load', reveal, {once: true});
  device.classList.add('swap');
  clearTimeout(swap);
  swap = setTimeout(() => {
    byId('np-title').textContent = title;
    byId('np-artist').textContent = artist;
    device.classList.remove('swap');
    for (const anim of device.querySelector('.np-q-shine').getAnimations({subtree: true})) anim.currentTime = 0;
  }, reduce.matches ? 0 : 160);
  position = start;
  favorite.setAttribute('aria-pressed', favorites.has(index));
  paint();
  cover((index + 1) % songs.length);
}

function schedule() {
  clearInterval(timer);
  const active = visible && !document.hidden;
  device.classList.toggle('sleeping', !active);
  if (!active) device.querySelector('video')?.pause();
  device.classList.toggle('paused', !playing);
  play.setAttribute('aria-label', playing ? t('Pause preview','Jeda demo') : t('Play preview','Putar demo'));
  if (!active || !playing || screen !== 'music') return;
  let ticks = 0;
  timer = setInterval(() => {
    if (++ticks === 5 || position >= 199) { change(1); ticks = 0; }
    else { position++; paint(); }
  }, 1000);
}

play.addEventListener('click', () => { playing = !playing; schedule(); });
byId('np-next').addEventListener('click', () => { change(1); schedule(); });
byId('np-prev').addEventListener('click', () => { change(-1); schedule(); });
seek.addEventListener('input', () => { position = seek.valueAsNumber; paint(); schedule(); });
favorite.addEventListener('click', () => {
  if (favorites.has(index)) favorites.delete(index); else favorites.add(index);
  favorite.setAttribute('aria-pressed', favorites.has(index));
});
reduce.addEventListener('change', () => { if (reduce.matches) { playing = false; schedule(); } });
if ('IntersectionObserver' in window) new IntersectionObserver(([entry]) => {
  visible = entry.isIntersecting;
  schedule();
}).observe(device);
document.addEventListener('visibilitychange', schedule);

const panel = byId('app-screen');
const content = byId('screen-body');
async function preview(event) {
  const control = event.target.closest('[data-preview]');
  if (!control) return;
  event.preventDefault();
  const next = control.dataset.preview;
  const outside = !device.contains(control);
  const token = ++navigation;
  if (next !== 'music') {
    let views;
    try { views = await import('./screens.js'); }
    catch { location.hash = 'explore'; return; }
    if (token !== navigation) return;
    byId('screen-title').textContent = views.names[next];
    views.render(content, next, light);
  } else {
    content.replaceChildren();
    light(cover(index));
  }
  screen = next;
  panel.hidden = next === 'music';
  music.classList.toggle('covered', !panel.hidden);
  music.inert = !panel.hidden;
  device.querySelectorAll('.np-tabs button').forEach(button => button.setAttribute('aria-pressed', button.dataset.preview === next));
  schedule();
  if (outside || !event.detail) {
    (panel.hidden ? play : byId('screen-title')).focus({preventScroll: true});
  }
  const bounds = device.getBoundingClientRect();
  if (outside || bounds.top < 60 || bounds.bottom > innerHeight) {
    device.scrollIntoView({block: bounds.height > innerHeight - 96 ? 'start' : 'center', behavior: reduce.matches ? 'instant' : 'smooth'});
  }
}
document.addEventListener('click', preview);
device.addEventListener('keydown', event => {
  if (event.key === 'Escape' && screen !== 'music') device.querySelector('[data-preview="music"]').click();
});
light(covers[0]);
paint();
schedule();
device.classList.add('interactive');
