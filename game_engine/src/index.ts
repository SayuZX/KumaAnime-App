import { Scene } from 'three';
import RAPIER from '@dimforge/rapier3d-compat';
import { connect, native, send, type Boot } from './bridge/host';
import type { Game } from './core/game';
import { prepareResources, resources } from './bridge/resources';
import { $ } from './ui/design';

let game: Game | undefined;
const loading = $('loading'),
  progress = loading.querySelector('progress')!;
function stage(label: string, percent: number) {
  if (native) send({ type: 'loading', percent, label });
  else {
    $('status').textContent = label;
    progress.value = percent;
  }
}
function failure(reason: unknown) {
  console.error(reason);
  const message = reason instanceof Error ? reason.message : 'Nova World gagal dimuat.';
  loading.classList.remove('done');
  loading.hidden = false;
  $('status').textContent = message;
  progress.hidden = true;
  $('retry').hidden = false;
  send({ type: 'error', message });
}
async function boot(b: Boot) {
  if (b.locale === 'en' || b.locale === 'id') document.documentElement.lang = b.locale;
  if (b.save && b.save.version !== 1) throw new Error('Versi simpanan tidak sesuai. Perbarui Nova World.');
  if (native) loading.hidden = true;
  else await resources.localPreview();
  stage('Membuka atlas…', 14);
  prepareResources(!native || b.highQuality === true);
  // esbuild inlines these literal imports in the same offline IIFE. Delay
  // initialization of module-level spawn tables until the atlas is verified.
  const { Game } = await import('./core/game');
  const { loadActors } = await import('./entities/actors');
  const { createLandscape } = await import('./world/landscape');
  const { Display } = await import('./renderer/display');
  const { loadSettings } = await import('./core/settings');
  const settings = loadSettings(b.save?.settings, b.saver, b.reduced);
  document.body.classList.toggle('reduced', settings.reduced);
  const canvas = $<HTMLCanvasElement>('view');
  const display = new Display(canvas, settings),
    scene = new Scene();
  canvas.addEventListener(
    'webglcontextlost',
    (e) => {
      e.preventDefault();
      game?.checkpoint();
      game?.dispose();
      failure(new Error('WebGL berhenti. Buka kembali perjalanan terakhir.'));
    },
    { once: true },
  );
  stage('Menyusun daratan dan langit…', 23);
  const astc = display.renderer.extensions.has('WEBGL_compressed_texture_astc');
  const models = loadActors();
  const land = createLandscape(scene, astc, display.renderer.extensions.has('WEBGL_multi_draw'));
  const ready = await Promise.allSettled([models, land, RAPIER.init()] as const);
  const [actors, world, physics] = ready;
  if (actors.status === 'rejected' || world.status === 'rejected' || physics.status === 'rejected') {
    if (actors.status === 'fulfilled') actors.value.dispose();
    if (world.status === 'fulfilled') world.value.dispose();
    display.dispose();
    throw ready.find((r) => r.status === 'rejected')!.reason;
  }
  stage('Menyiapkan perjalanan…', 72);
  game = new Game(b, settings, display, scene, world.value, actors.value);
  game.sound.configureSpatial(b.spatial);
  stage('Menyiapkan pencahayaan…', 86);
  if (!(await game.start(() => stage('Menyalakan lentera…', 96)))) return;
  if (native) return;
  progress.value = 100;
  loading.classList.add('done');
  setTimeout(() => {
    if (loading.classList.contains('done')) loading.hidden = true;
  }, 480);
}
$('retry').onclick = () => location.reload();
try {
  connect(
    (b) =>
      void boot(b).catch((error) => {
        game?.dispose();
        failure(error);
      }),
    (m) => {
      if (m.type === 'spatial') game?.sound.configureSpatial(m.values);
      else if (m.type === 'disposeAudio') game?.sound.dispose();
      else game?.receive(m);
    },
  );
} catch (error) {
  failure(error);
}
