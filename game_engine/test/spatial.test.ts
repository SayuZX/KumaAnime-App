import assert from 'node:assert/strict';
import { test } from 'node:test';
import { peakCurve, spatialMix } from '../src/audio/spatial';
import { Soundscape } from '../src/audio/sound';
import { loadSettings } from '../src/core/settings';

const neutral = [1, 1, 0, 0, 30, 1, 0, 0];

test('missing, disabled and malformed spatial settings select the original game audio', () => {
  assert.equal(spatialMix(), undefined);
  assert.equal(spatialMix([0, 1.6, 1, 0.35, 75, 4, 3, 2]), undefined);
  assert.equal(spatialMix(neutral.slice(1)), undefined);
  for (const [index, invalid] of [1.1, -1, 3, 1, Infinity, NaN, 9, 0.5].entries()) {
    const values = neutral.slice();
    values[index] = invalid;
    assert.equal(spatialMix(values), undefined);
  }
});

test('virtual speakers preserve hard pans, centered sources and the intended mid/side ratio', () => {
  function speakers(width: number, l: number, r: number) {
    const { same, cross } = spatialMix([1, width, 0, 0, 30, 1, 0, 0])!;
    return [same * l + cross * r, cross * l + same * r];
  }
  assert.deepEqual(speakers(1, 0, 1), [0, 1]);
  assert.deepEqual(speakers(1, 1, 0), [1, 0]);
  assert.deepEqual(speakers(0, 1, 0), [0.5, 0.5]);
  assert.deepEqual(speakers(1.6, 1, 1), [1, 1]);
  assert.deepEqual(speakers(1.6, 1, -1), [1.6, -1.6]);
  const narrow = spatialMix(neutral)!;
  const wide = spatialMix([0.3, 1.6, 0, 0, 60, 2, 0, 0])!;
  assert.ok(wide.trim < narrow.trim);
  assert.equal(wide.dry + wide.wet, 1);
  assert.ok(Math.abs(Math.atan2(wide.x, -wide.z) - Math.PI / 3) < 1e-9);
  assert.ok(Math.abs(Math.hypot(wide.x, wide.z) - 2) < 1e-9);
  assert.ok(wide.direct < narrow.direct);
});

test('room size shifts energy later without runaway feedback; zero reverb has no tail', () => {
  const dry = spatialMix(neutral)!;
  assert.equal(dry.early + dry.late + dry.feedback, 0);
  const small = spatialMix([1, 1, 0, 0.35, 75, 4, 0, 0])!;
  const large = spatialMix([1, 1, 1, 0.35, 75, 4, 0, 0])!;
  assert.ok(large.early < small.early && large.late > small.late);
  assert.ok(large.feedback > small.feedback && large.feedback < 1);
  // Worst-case total room response to a unit impulse, including every echo.
  assert.ok(large.early + large.late / (1 - large.feedback) < 1);
});

test('wet output preserves quiet peaks, applies dB trim and compresses only near full scale', () => {
  const flat = spatialMix(neutral)!;
  const warm = spatialMix([1, 1, 0, 0, 30, 1, -6, 1])!;
  const bright = spatialMix([1, 1, 0, 0, 30, 1, 3, 2])!;
  assert.ok(warm.shelf < flat.shelf && bright.shelf > flat.shelf);
  assert.ok(Math.abs(20 * Math.log10(warm.trim / flat.trim) + 6) < 1e-9);
  const curve = peakCurve();
  const middle = (curve.length - 1) / 2;
  for (const sample of [-0.75, -0.5, 0, 0.25, 0.75]) {
    assert.equal(curve[middle + sample * flat.trim * middle], sample);
  }
  assert.ok(curve[0] > -1 && curve[0] < -0.95 && curve[0] === -curve[curve.length - 1]);
  for (let i = 1; i < curve.length; i++) assert.ok(curve[i] >= curve[i - 1]);
});

test('a blocked device is retried after interruption, never while muted, paused or disposed', (t) => {
  let attempts = 0;
  const previous = Object.getOwnPropertyDescriptor(globalThis, 'window');
  class BusyContext {
    constructor() {
      attempts++;
      throw new DOMException('Device busy', 'NotAllowedError');
    }
  }
  Object.defineProperty(globalThis, 'window', { configurable: true, value: { AudioContext: BusyContext } });
  t.after(() => {
    if (previous) Object.defineProperty(globalThis, 'window', previous);
    else Reflect.deleteProperty(globalThis, 'window');
  });
  const settings = loadSettings({ sound: false, music: false });
  const world = new Soundscape(settings);
  world.configureSpatial(neutral);
  world.enable();
  world.pause();
  settings.sound = true;
  world.volume();
  world.enable();
  assert.equal(attempts, 0);
  world.resume();
  assert.equal(attempts, 1);
  world.enable();
  assert.equal(attempts, 2);
  world.dispose();
  world.resume();
  world.enable();
  assert.equal(attempts, 2);
});
