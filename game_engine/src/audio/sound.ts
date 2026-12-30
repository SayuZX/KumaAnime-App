import type { Effect, Settings } from '../core/model';
import type { Region } from '../world/atlas';
import type { Surface } from '../player/movement/gait';
import { contacts } from '../world/data';
import { SpatialOutput } from './spatial';

const scale = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21];
const melody = [
  5, 3, 2, 1, 0, 2, 3, 4, 6, 5, 3, 2, 1, 0, 2, 3, 4, 7, 6, 4, 3, 2, 1, 0, 2, 3, 4, 5, 7, 6, 5, 3,
];
export class Soundscape {
  private audio?: AudioContext;
  private output?: SpatialOutput;
  private spatial?: readonly number[];
  private paused = false;
  private unlocked = false;
  private disposed = false;
  private music?: GainNode;
  private effects?: GainNode;
  private step = 0;
  private next = 0;
  private noise?: AudioBuffer;
  private foot = 1;
  constructor(private settings: Settings) {}
  configureSpatial(values?: readonly number[]) {
    this.spatial = values;
    this.output?.configure(values);
  }
  enable() {
    if (this.disposed || this.paused) return;
    this.unlocked = true;
    if (!this.settings.sound && !this.settings.music) return;
    if (!this.audio && 'AudioContext' in window) {
      let a: AudioContext;
      try {
        a = new window.AudioContext({ sampleRate: 44100, latencyHint: 'interactive' });
      } catch {
        // The WebView can refuse a new audio device during an interruption.
        return;
      }
      this.audio = a;
      this.music = a.createGain();
      this.effects = a.createGain();
      try {
        this.output = new SpatialOutput(a);
        this.output.configure(this.spatial);
      } catch {
        this.output?.dispose();
        this.output = undefined;
      }
      const bus = this.output?.input ?? a.destination;
      this.music.connect(bus);
      this.effects.connect(bus);
      this.volume();
    }
    const a = this.audio;
    if (a && a.state !== 'running' && a.state !== 'closed') void a.resume().catch(() => {});
  }
  volume() {
    if (!this.audio) {
      if (this.unlocked) this.enable();
      return;
    }
    if (!this.settings.sound && !this.settings.music) {
      this.closeAudio();
      return;
    }
    this.music!.gain.setTargetAtTime(this.settings.music ? 0.34 : 0, this.audio.currentTime, 0.12);
    this.effects!.gain.setTargetAtTime(this.settings.sound ? 0.45 : 0, this.audio.currentTime, 0.03);
  }
  private note(
    out: AudioNode,
    hz: number,
    end: number,
    time: number,
    duration: number,
    level: number,
    wave: OscillatorType = 'sine',
    pan = 0,
  ) {
    const a = this.audio!;
    const source = a.createOscillator(),
      envelope = a.createGain();
    source.type = wave;
    source.frequency.setValueAtTime(hz, time);
    if (end !== hz) source.frequency.exponentialRampToValueAtTime(end, time + duration);
    const g = envelope.gain;
    g.setValueAtTime(0.0001, time);
    g.exponentialRampToValueAtTime(level, time + Math.min(0.08, duration * 0.17));
    g.exponentialRampToValueAtTime(0.0001, time + duration);
    source.connect(envelope);
    if (pan) {
      const panner = a.createStereoPanner();
      panner.pan.value = pan;
      envelope.connect(panner);
      panner.connect(out);
    } else envelope.connect(out);
    source.start(time);
    source.stop(time + duration + 0.01);
  }
  play(kind: Effect, pan: number, strength: number) {
    if (!this.settings.sound || this.audio?.state !== 'running') return;
    const t = this.audio.currentTime,
      out = this.effects!,
      level = Math.min(0.4, 0.17 * strength);
    if (kind === 'loot' || kind === 'heal' || kind === 'warp' || kind === 'spark') {
      [522, 659, 784, 1046].forEach((f, i) =>
        this.note(out, f, f * 1.002, t + i * 0.07, 0.65, level * 0.67, 'sine', pan),
      );
    } else if (kind === 'hit' || kind === 'shock') {
      this.note(out, 220, 48, t, 0.19, level * 1.45, 'triangle', pan);
      this.note(out, 720, 140, t, 0.07, level * 0.62, 'sine', pan);
    } else {
      const hz = kind === 'frost' ? 1300 : kind === 'warning' ? 150 : kind === 'fire' ? 90 : 550;
      this.note(out, hz, hz * 0.22, t, 0.24, level, 'triangle', pan);
    }
  }
  private rustle(at: number, duration: number, hz: number, level: number) {
    const a = this.audio!;
    if (!this.noise) {
      this.noise = a.createBuffer(1, Math.floor(a.sampleRate * 0.36), a.sampleRate);
      const data = this.noise.getChannelData(0);
      for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
    }
    const source = a.createBufferSource(),
      filter = a.createBiquadFilter(),
      envelope = a.createGain();
    source.buffer = this.noise;
    source.loop = true;
    filter.type = 'lowpass';
    filter.frequency.setValueAtTime(hz, at);
    filter.frequency.exponentialRampToValueAtTime(hz * 0.26, at + duration);
    envelope.gain.setValueAtTime(0.0001, at);
    envelope.gain.linearRampToValueAtTime(level, at + 0.008);
    envelope.gain.exponentialRampToValueAtTime(0.0001, at + duration);
    source.connect(filter).connect(envelope).connect(this.effects!);
    source.start(at, Math.random() * this.noise.duration);
    source.stop(at + duration);
  }
  footstep(surface: Surface, landing: boolean) {
    if (!this.settings.sound || this.audio?.state !== 'running') return;
    const t = this.audio.currentTime,
      out = this.effects!,
      c = contacts[surface];
    this.foot = -this.foot;
    const pitch = c.pitch * (1 + this.foot * 0.047) * (landing ? 0.8 : 1);
    const gain = landing ? 1.65 : 1;
    this.rustle(t, c.duration * gain, c.cutoff, c.noise * gain);
    this.note(out, pitch, pitch * 0.45, t, 0.095 * gain, 0.073 * gain, 'triangle', this.foot * 0.09);
    if (surface === 'water') this.note(out, 290, 645, t + 0.04, 0.115, 0.038 * gain);
    if (landing) this.note(out, 116, 42, t, 0.21, 0.19);
  }
  thunder() {
    if (!this.settings.sound || this.audio?.state !== 'running') return;
    const t = this.audio.currentTime + 0.24;
    this.rustle(t, 0.65, 1200, 0.52);
    this.rustle(t + 0.07, 3.4, 195, 1.4);
    this.note(this.effects!, 79, 31, t, 2.6, 0.21, 'triangle', -0.27);
    this.note(this.effects!, 61, 34, t + 0.39, 2.4, 0.14, 'sine', 0.35);
  }
  tick(region: Region, night: boolean, battle: boolean) {
    if (this.audio?.state !== 'running') return;
    const t = this.audio.currentTime;
    if (!this.settings.music || t < this.next - 0.125) return;
    const at = Math.max(t, this.next),
      i = this.step++ % melody.length,
      out = this.music!;
    const base = battle ? 146.83 : region === 'beach' ? 174.61 : night || region === 'cave' ? 110 : 130.81;
    const freq = base * 2 ** (scale[melody[i]] / 12);
    this.note(out, freq, freq, at, 1.35, 0.18, 'triangle', Math.sin(i * 0.23) * 0.44);
    if (i % 4 === 0) {
      const root = base * 2 ** ([0, -5, -3, -7, 0, -3, -5, -7][i / 4] / 12);
      this.note(out, root, root, at, 3, 0.27);
      this.note(out, root * 1.5, root * 1.502, at + 0.16, 2.9, 0.14);
    }
    if (battle) this.note(out, 120, 52, at, 0.2, 0.22, 'triangle');
    this.next = at + (battle ? 0.29 : night ? 0.76 : 0.56);
  }
  pause() {
    this.paused = true;
    const a = this.audio;
    if (a && a.state !== 'closed') {
      void a.suspend().then(() => {
        // A quick return may arrive before suspend finishes on the audio thread.
        if (!this.paused && this.audio === a) this.enable();
      }, () => {
        if (this.paused && this.audio === a) this.closeAudio();
      });
    }
  }
  resume() {
    this.paused = false;
    if (this.unlocked) this.enable();
  }
  private closeAudio() {
    this.output?.dispose();
    this.output = undefined;
    void this.audio?.close().catch(() => {});
    this.audio = undefined;
    this.music = undefined;
    this.effects = undefined;
    this.noise = undefined;
    this.next = 0;
  }
  dispose() {
    this.disposed = true;
    this.closeAudio();
  }
}
