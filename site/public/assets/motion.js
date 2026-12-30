// SPDX-License-Identifier: GPL-3.0-only | Adapted for Nova, 2026. See /licenses/NOTICE.txt.
// Existing app versions and bookmarks still use the former landing-page anchors.
if (location.pathname === '/' || location.pathname === '/id/') {
  const target = new Map([['#download', 'download'], ['#everywhere', 'download'],
    ['#whats-new', 'updates'], ['#incremental', 'updates#incremental']]).get(location.hash);
  if (target) location.replace(location.pathname + target);
}
const nav = document.getElementById('nav');
function onScroll() { nav.classList.toggle('scrolled', scrollY > 8); }
addEventListener('scroll', onScroll, {passive: true});
onScroll();

const mouse = matchMedia('(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)');
const root = document.documentElement;
const dot = document.getElementById('cDot');
const ring = document.getElementById('cRing');
let x, y, rx, ry, frame = 0, scale = 1, target = 1, pressed = false;

function hide() {
  cancelAnimationFrame(frame);
  frame = 0;
  rx = ry = undefined;
  pressed = false;
  root.classList.remove('fx-cursor');
}
function animate() {
  rx += (x - rx) * .16;
  ry += (y - ry) * .16;
  scale += (target - scale) * .22;
  ring.style.transform = `translate3d(${rx}px,${ry}px,0) scale(${scale.toFixed(3)})`;
  ring.classList.toggle('hot', scale > 1.3);
  frame = Math.abs(rx-x) + Math.abs(ry-y) + Math.abs(scale-target) > .005 ? requestAnimationFrame(animate) : 0;
}
function follow(event) {
  if (!mouse.matches || event.pointerType === 'touch') return hide();
  if (event.type === 'pointerdown') pressed = true;
  if (event.type === 'pointerup') pressed = false;
  x = event.clientX; y = event.clientY;
  rx ??= x; ry ??= y;
  target = pressed ? .8 : event.target.closest('a, button, summary, input, select, video') ? 1.7 : 1;
  root.classList.add('fx-cursor');
  dot.style.transform = `translate3d(${x}px,${y}px,0)`;
  if (!frame) frame = requestAnimationFrame(animate);
}
for (const type of ['pointermove','pointerover','pointerdown','pointerup']) document.addEventListener(type, follow, {passive: true});
root.addEventListener('pointerleave', hide);
document.addEventListener('pointercancel', hide);
document.addEventListener('visibilitychange', hide);
mouse.addEventListener('change', hide);
