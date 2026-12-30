const fade = 0.025;
const headroom = 4;

// Web Audio clamps WaveShaper inputs to ±1. Reserve headroom for coincident
// effects and let a short, symmetric knee catch just the hot peaks, without
// inserting a compressor's lookahead delay in front of gameplay cues.
export function peakCurve() {
  const curve = new Float32Array(2049);
  const middle = (curve.length - 1) / 2;
  for (let i = 0; i <= middle; i++) {
    const x = headroom * i / middle;
    const limited = x <= 0.85 ? x : 0.85 + 0.14 * Math.tanh((x - 0.85) / 0.14);
    curve[middle - i] = -limited;
    curve[middle + i] = limited;
  }
  return curve;
}

export interface SpatialMix {
  dry: number;
  wet: number;
  trim: number;
  direct: number;
  same: number;
  cross: number;
  x: number;
  z: number;
  shelf: number;
  early: number;
  late: number;
  feedback: number;
}

// SpatialSettings.values, not part of the character's saved game settings.
export function spatialMix(values?: readonly number[]): SpatialMix | undefined {
  if (!Array.isArray(values) || values.length !== 8) return;
  for (const value of values) if (!Number.isFinite(value)) return;
  const [mix, width, room, reverb, angle, distance, gain, profile] = values;
  if (
    mix <= 0 || mix > 1 || width < 0 || width > 1.6 || room < 0 || room > 1 ||
    reverb < 0 || reverb > 0.35 || angle < 15 || angle > 75 || distance < 0.5 || distance > 4 ||
    gain < -12 || gain > 3 || !Number.isInteger(profile) || profile < 0 || profile > 2
  ) return;
  const radians = angle * Math.PI / 180;
  const scale = Math.sqrt(Math.max(1, (1 + width * width) / 2));
  const send = reverb * (0.65 + 0.2 * distance);
  return {
    dry: 1 - mix,
    wet: mix,
    trim: 10 ** (gain / 20) / (headroom * scale),
    direct: 1 / (1 + 0.17 * (distance - 1)),
    same: (1 + width) / 2,
    cross: (1 - width) / 2,
    x: distance * Math.sin(radians),
    z: -distance * Math.cos(radians),
    shelf: (profile === 1 ? -1.8 : profile === 2 ? 0.9 : 0) - 0.5 * (distance - 1),
    early: send * (0.85 - 0.5 * room),
    late: send * (0.15 + 0.5 * room),
    feedback: reverb > 0 ? 0.13 + 0.45 * room : 0,
  };
}

interface Speakers {
  wet: AudioParam;
  update(mix: SpatialMix, now: number, smooth: boolean): void;
  disconnect(): void;
}

function set(param: AudioParam, value: number, now: number, smooth: boolean) {
  if (smooth && typeof param.cancelAndHoldAtTime === 'function') param.cancelAndHoldAtTime(now);
  else {
    const previous = param.value;
    param.cancelScheduledValues(now);
    param.setValueAtTime(smooth ? previous : value, now);
  }
  if (smooth) param.linearRampToValueAtTime(value, now + fade);
}

function speakers(audio: BaseAudioContext, input: AudioNode): Speakers {
  const split = audio.createChannelSplitter(2);
  const tone = audio.createBiquadFilter();
  tone.type = 'highshelf';
  tone.frequency.value = 4500;
  function speaker(channel: number) {
    const same = audio.createGain(), cross = audio.createGain();
    const pan = audio.createPanner();
    pan.panningModel = 'HRTF';
    if (pan.panningModel !== 'HRTF') throw new Error('HRTF unavailable');
    // Distance attenuation is applied below, independently of the room return.
    pan.rolloffFactor = 0;
    split.connect(same, channel).connect(pan);
    split.connect(cross, 1 - channel).connect(pan);
    pan.connect(tone);
    return { same, cross, pan };
  }
  const pair = [speaker(0), speaker(1)];
  const direct = audio.createGain(), trim = audio.createGain(), wet = audio.createGain();
  const limiter = audio.createWaveShaper();
  limiter.curve = peakCurve();
  wet.gain.value = 0;
  tone.connect(direct).connect(trim).connect(limiter).connect(wet);
  // Fixed taps avoid pitch sweeps on changes of room size. Only the late
  // reflection recirculates, never the direct path or the dry game buses.
  function reflection(seconds: number) {
    const delay = audio.createDelay(0.05), level = audio.createGain();
    delay.delayTime.value = seconds;
    tone.connect(delay).connect(level).connect(trim);
    return { delay, level };
  }
  const early = reflection(0.013), late = reflection(0.037);
  const feedback = audio.createGain();
  feedback.gain.value = 0;
  late.delay.connect(feedback).connect(late.delay);
  wet.connect(audio.destination);
  input.connect(split);
  return {
    wet: wet.gain,
    update(mix, now, smooth) {
      for (const [i, { same, cross, pan }] of pair.entries()) {
        set(same.gain, mix.same, now, smooth);
        set(cross.gain, mix.cross, now, smooth);
        set(pan.positionX, i === 0 ? -mix.x : mix.x, now, smooth);
        set(pan.positionZ, mix.z, now, smooth);
      }
      set(tone.gain, mix.shelf, now, smooth);
      set(trim.gain, mix.trim, now, smooth);
      set(direct.gain, mix.direct, now, smooth);
      set(early.level.gain, mix.early, now, smooth);
      set(late.level.gain, mix.late, now, smooth);
      set(feedback.gain, mix.feedback, now, smooth);
    },
    disconnect() {
      input.disconnect(split);
      feedback.disconnect();
      wet.disconnect();
    },
  };
}

export class SpatialOutput {
  readonly input: GainNode;
  private readonly dry: GainNode;
  private graph?: Speakers;
  private release?: number;

  constructor(private audio: BaseAudioContext) {
    this.input = audio.createGain();
    // Upmix centered mono effects before the discrete channel splitter.
    this.input.channelCountMode = 'explicit';
    this.input.channelCount = 2;
    this.dry = audio.createGain();
    this.input.connect(this.dry).connect(audio.destination);
  }

  configure(values?: readonly number[]) {
    clearTimeout(this.release);
    const { sampleRate, destination } = this.audio;
    const supported = destination.channelCount === 2 && sampleRate >= 32000 && sampleRate <= 96000;
    const mix = supported ? spatialMix(values) : undefined;
    if (!mix && !this.graph) return;
    const now = this.audio.currentTime, running = this.audio.state === 'running';
    try {
      if (mix) {
        const smooth = running && !!this.graph;
        this.graph ??= speakers(this.audio, this.input);
        this.graph.update(mix, now, smooth);
      }
      set(this.graph!.wet, mix?.wet ?? 0, now, running);
      set(this.dry.gain, mix?.dry ?? 1, now, running);
      if (!mix) {
        if (running) this.release = window.setTimeout(() => this.bypass(), fade * 1000 + 10);
        else this.bypass();
      }
    } catch {
      // Partial Web Audio implementations must not silence or stop gameplay.
      this.bypass();
    }
  }

  private bypass() {
    this.graph?.disconnect();
    this.graph = undefined;
    set(this.dry.gain, 1, this.audio.currentTime, false);
  }

  dispose() {
    clearTimeout(this.release);
    this.graph?.disconnect();
    this.graph = undefined;
    this.input.disconnect();
    this.dry.disconnect();
  }
}
