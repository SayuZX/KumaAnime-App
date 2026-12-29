import type { Traveller } from '../physics/movement';
import type { AnimationStateMachine } from './animation_state_machine';
import type { Rig } from './rig';
import { clamp01, response } from './animation_blender';
import { idle } from '../world/data';

export class IdleAnimation {
  breath = 0;
  look = 0;
  wind = 0;
  settle = 0;
  private follow = 0;
  private flutter = 0;
  private drift = 0;
  private sway = 0;

  update(rig: Rig, state: AnimationStateMachine, dt: number, detail: number, player?: Traveller) {
    const { w, clock: t, step, age, move, fast, bank, landing } = state;
    const quiet = w.idle * clamp01((age - idle.delay) / idle.fade);
    this.breath = Math.sin(idle.breath * t) + 0.14 * Math.sin(idle.pulse * t);
    this.look = quiet * Math.sin(age * idle.look);
    this.settle = quiet * Math.sin(age * idle.settle) * 0.033;
    this.wind = Math.sin(t * idle.wind + 0.3);
    const blink = 1 - 0.97 * Math.max(0, 1 - Math.abs(((t + 0.4) % idle.blink) - idle.close) * 13);
    const trailing = player ? clamp01(player.speed * 0.12 - player.verticalSpeed * 0.06) : move;
    const pull = response(9, dt),
      lag = response(5.4, dt);
    this.follow += (trailing - this.follow) * pull;
    this.flutter += (this.follow - this.flutter) * lag;
    this.drift += (bank - this.drift) * pull;
    this.sway += (this.drift - this.sway) * lag;
    const b = rig.bones,
      speed = move + 0.2 * fast,
      dash = w.dash + w.dodge;
    const beat = Math.cos(step * 2) * move;
    b.tie.rotation.set(
      -0.183 * speed - 0.181 * w.jump - 0.11 * dash + 0.039 * this.wind - 0.41 * this.follow + 0.16 * landing,
      0.061 * Math.sin(t * 2.1) - 0.82 * this.drift,
      0.042 * Math.sin(t * 2.81) - this.drift,
    );
    if (detail > 0) {
      b.fall.rotation.set(
        -0.172 * speed - 0.15 * w.jump + 0.065 * Math.sin(t * 3.1 - 1) + 0.08 * beat - 0.34 * this.flutter,
        0.077 * this.wind - 0.43 * this.sway,
        0.076 * Math.sin(t * 2.47 - 0.56) - 0.52 * this.sway,
      );
      b.tip.rotation.set(
        0.087 * Math.sin(t * 3.2 - 2) + 0.121 * Math.sin(2 * step - 0.85) * move,
        0.162 * Math.sin(t * 2.42),
        0.105 * Math.sin(t * 2.24 - 1.12) - 0.72 * this.sway,
      );
    }
    const drape = w.ride * 0.48 + w.swim * 0.35 + this.follow * 0.29 + w.glide * 0.73;
    for (const l of rig.limbs) {
      const s = l.s,
        trail = Math.sin(3 * t + s * 0.66);
      l.eye.scale.y = blink;
      l.cape.rotation.set(
        -0.035 -
          0.14 * move -
          0.112 * fast -
          0.19 * w.jump -
          0.184 * dash -
          drape +
          0.023 * trail +
          0.035 * beat,
        0.033 * trail - this.drift * 0.55,
        s * (0.018 + 0.053 * speed + 0.103 * w.jump + 0.139 * w.ride + 0.78 * w.glide),
      );
      if (detail <= 0) continue;
      l.tail.rotation.set(
        -0.15 * speed -
          0.095 * w.jump +
          0.072 * Math.sin(t * 3 - 0.62 + s * 0.66) +
          0.073 * beat -
          0.23 * this.flutter,
        0.081 * trail - 0.43 * this.sway,
        s * (0.019 + 0.054 * move) - 0.36 * this.sway,
      );
      l.ribbon.rotation.set(
        -0.15 * speed + 0.081 * trail - 0.184 * w.jump,
        -s * 0.143 * speed,
        0.051 * Math.sin(3.57 * t),
      );
      l.stream.rotation.set(
        -0.21 * speed + 0.113 * Math.sin(3 * t + s * 0.66 - 0.93) - this.flutter * 0.22,
        0.126 * trail - 0.64 * this.sway,
        s * 0.119 * Math.sin(3.48 * t - 0.63),
      );
    }
  }
}
