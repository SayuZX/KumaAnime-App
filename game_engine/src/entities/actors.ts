import { Color, DoubleSide, Group, Mesh, MeshToonMaterial, SkinnedMesh, Sphere, Vector3 } from 'three';
import type { Object3D } from 'three';
import { clone } from 'three/addons/utils/SkeletonUtils.js';
import { models } from '../bridge/resources';
import type { Appearance, Motion } from '../core/model';
import type { Traveller } from '../physics/movement';
import { loadLibrary } from '../renderer/glb';
import { AnimationManager } from '../animation/animation_manager';
import type { RigName } from '../animation/rig';
import type { Weapon } from '../combat/strikes';
import type { Swing } from '../animation/animation_events';

export interface Actor {
  root: Group;
  update(motion: Motion, dt: number, detail?: number, player?: Traveller, swing?: Swing): void;
  equip(weapon: Weapon | null): void;
  tip(out: Vector3): void;
  style(a: Appearance): void;
  setLod(shadows: boolean, distant: boolean): void;
  dispose(): void;
}
export interface Actors {
  hero(appearance: Appearance): Actor;
  creature(kind: 'boss' | 'pet' | 'mount'): Actor;
  dispose(): void;
}

const hair = [
  [0xe7e5ff, 0x928cc7, 0xfffaff],
  [0x393363, 0x181535, 0x786da6],
  [0xffbd57, 0xb65036, 0xffe493],
  [0xf96c8a, 0x8a2e63, 0xffb8b9],
];
const coats = [
  [0x2165b7, 0x182d5c, 0x40ddf0],
  [0xc52950, 0x492044, 0xff9579],
  [0x784cc2, 0x2e1c57, 0xea90fa],
  [0x138677, 0x0c3745, 0x85f5b6],
];
const skin = [0xffceb1, 0xd78b62, 0x965435, 0xffe5d0];
const metals = [0xffca62, 0xe0edff, 0xff9b7b, 0x534764];
const gems = [0x27ffe2, 0xffab28, 0xc689ff, 0xff5086];
const blades = [0xb2fcff, 0xffed9d, 0xe3ceff, 0xffb3ca];
const mantles: Record<string, number[]> = {
  sakura: [0xf63d87, 0xffb2c8, 0xff89f8],
  amber: [0xea5a1c, 0xffbd54, 0xffdb6f],
  frost: [0x227dde, 0x93efff, 0x75fcff],
};
const variants: Record<string, number[]> = {
  mount: [0xe8e5ff, 0x454791, 0x3affde, 0xf7d36b],
  lumi: [0x73d7ff, 0x394c93, 0x36ffe1, 0xffcc6b],
  nara: [0xff9a4c, 0x922f43, 0xffbc4d, 0xffd983],
  runa: [0xbe8fff, 0x5b397f, 0xff77f9, 0xffeec7],
  boss0: [0x5d4398, 0x221c40, 0x40e4ff, 0xc4abff],
  boss1: [0xac355b, 0x371c45, 0xff4a25, 0xffb454],
  boss2: [0x68209a, 0x1c1331, 0xff4fc4, 0xffdf83],
};
const normal: Appearance = { hair: 0, coat: 0, skin: 0, weapon: 0, armor: 0, cosmetic: '' };
const bounds: Record<RigName, number> = { aira: 2.13, boss: 4.32, pet: 0.81, mount: 1.59 };
const lengths: Record<Weapon, number> = {
  sword: 1.142,
  spear: 1.54,
  staff: 1.47,
  greatsword: 1.38,
  bow: 0.82,
};

// One skinned draw per actor, with per-instance palettes. The generator bakes
// original inks into COLOR_0 so the exported asset also works in glTF viewers.
class Wardrobe {
  readonly material = new MeshToonMaterial({ vertexColors: true, side: DoubleSide });
  private readonly colors = [new Color()];
  private readonly ink: Record<string, Color> = {};
  private readonly gain: Record<string, number> = {};
  private readonly glow = { value: 1 };
  private readonly detail = { value: 0.5 };
  constructor(original: Record<string, number>) {
    for (const [name, rgb] of Object.entries(original)) {
      const color = new Color(rgb);
      this.gain[name] = 1 / Math.max(color.r, color.g, color.b);
      this.ink[name] = color;
      this.colors.push(color);
    }
    const cacheKey = `nova-actor-${this.colors.length}`;
    this.material.customProgramCacheKey = () => cacheKey;
    this.material.onBeforeCompile = (shader) => {
      shader.uniforms.actorDyes = { value: this.colors };
      shader.uniforms.actorGlow = this.glow;
      shader.uniforms.actorDetail = this.detail;
      shader.vertexShader =
        `uniform vec3 actorDyes[${this.colors.length}];\nvarying float vFlux;\n` +
        shader.vertexShader.replace(
          '#include <color_vertex>',
          `
        #include <color_vertex>
        if(uv.x>0.5) vColor.rgb = actorDyes[int(uv.x)] * max(max(color.r,color.g),color.b);
        vFlux=uv.y;
      `,
        );
      shader.fragmentShader =
        'uniform float actorGlow, actorDetail;\nvarying float vFlux;\n' +
        shader.fragmentShader.replace(
          '#include <opaque_fragment>',
          `
        outgoingLight += diffuseColor.rgb * (vFlux * actorGlow + .09);
        if (actorDetail > 0.) {
          vec3 viewDir = normalize(vViewPosition);
          float edge = 1.0 - saturate(dot(normal,viewDir));
          float rim = smoothstep(.70 - .14 * actorDetail, .96, edge);
          outgoingLight += vec3(.095,.136,.19) * rim * (.25+diffuseColor.rgb) * (.6+.8*actorDetail);
          if (actorDetail > .5) {
            vec3 halfLight = normalize(viewDir + vec3(-.46,.75,.48));
            float glint = smoothstep(.88,.995,dot(normal,halfLight));
            outgoingLight += vec3(1.,.87,.68) * glint * (.048 + .23*vFlux) * actorDetail;
          }
        }
        #include <opaque_fragment>
      `,
        );
    };
  }
  apply(kind: RigName, a: Appearance) {
    const dyes = this.ink;
    const [base, under, shine] = hair[a.hair],
      [coat, hem, lining] = coats[a.coat];
    dyes.hair.setHex(base);
    dyes.under.setHex(under);
    dyes.shine.setHex(shine);
    dyes.coat.setHex(coat);
    dyes.hem.setHex(hem);
    dyes.lining.setHex(lining);
    dyes.skin.setHex(skin[a.skin]);
    dyes.metal.setHex(metals[a.armor]);
    dyes.gem.setHex(gems[a.weapon]);
    dyes.blade.setHex(blades[a.weapon]);
    const [theme, tier] = a.cosmetic.split('-');
    const silk = mantles[theme];
    dyes.silk.setHex(silk?.[0] ?? 0xed364e);
    dyes.bow.setHex(silk?.[1] ?? 0xff9778);
    dyes.crest.setHex(silk?.[2] ?? 0x63fff2);
    if (tier === 'silver') {
      dyes.bow.setHex(0xf1f5ff);
      dyes.lining.setHex(0xb5cefc);
    }
    if (tier === 'prism') {
      dyes.bow.setHex(0x60ffe7);
      dyes.lining.setHex(0xe490ff);
      dyes.crest.setHex(0xffb5fb);
    }
    if (tier === 'gold') {
      dyes.bow.setHex(0xffcc48);
      dyes.lining.setHex(0xffba2f);
      dyes.crest.setHex(0xfffdac);
    }
    if (kind !== 'aira') {
      const key =
        kind === 'pet' ? a.cosmetic || 'lumi' : kind === 'boss' ? `boss${Math.min(a.weapon, 2)}` : kind;
      const [fur, tuft, glow, metal] = variants[key] ?? variants.lumi;
      dyes.fur.setHex(fur).multiplyScalar(this.gain.fur);
      dyes.tuft.setHex(tuft).multiplyScalar(this.gain.tuft);
      dyes.gem.setHex(glow);
      dyes.metal.setHex(metal);
      dyes.lining.setHex(glow);
    }
    for (const name in dyes)
      if (name !== 'fur' && name !== 'tuft') dyes[name].multiplyScalar(this.gain[name]);
  }
  illuminate(power: number, detail: number) {
    this.glow.value = power;
    this.detail.value = detail * 0.25;
  }
}

// Three traverses invisible subtrees when propagating world matrices. A culled
// actor need not rebuild a complete bone hierarchy until it re-enters view.
class ActorRoot extends Group {
  override updateMatrixWorld(force?: boolean) {
    if (this.visible) super.updateMatrixWorld(force);
  }
}

class Character implements Actor {
  readonly root = new ActorRoot();
  private readonly animation: AnimationManager;
  private held?: Mesh;
  private unarmed = false;
  private readonly mesh: SkinnedMesh;
  private readonly localGeometry;
  private readonly farGeometry;
  private readonly outfit: Wardrobe;
  private styled = -1;
  private costume = '';
  private flare = 0;
  constructor(
    private kind: RigName,
    private readonly library: Object3D,
    a: Appearance,
    private live: Set<Actor>,
  ) {
    const source = library.getObjectByName(kind)!;
    const instance = clone(source);
    this.root.add(instance);
    const mesh = (this.mesh = instance.children.find(
      (obj): obj is SkinnedMesh => obj instanceof SkinnedMesh,
    )!);
    this.localGeometry = mesh.geometry;
    this.farGeometry =
      kind === 'aira' ? (library.getObjectByName('aira_far') as SkinnedMesh).geometry : mesh.geometry;
    this.outfit = new Wardrobe(source.userData.inks);
    mesh.material = this.outfit.material;
    mesh.castShadow = mesh.receiveShadow = true;
    mesh.boundingSphere = new Sphere(new Vector3(0, bounds[kind] * 0.46, 0), bounds[kind]);
    this.animation = new AnimationManager(kind, mesh.skeleton, this.root);
    this.style(a);
    live.add(this);
  }
  style(a: Appearance) {
    const signature = a.hair | (a.coat << 2) | (a.skin << 4) | (a.weapon << 6) | (a.armor << 8);
    if (this.styled === signature && this.costume === a.cosmetic) return;
    this.styled = signature;
    this.costume = a.cosmetic;
    this.animation.rig.variant(a.cosmetic, a.weapon);
    if (this.unarmed || this.animation.weapon !== 'sword')
      this.animation.rig.bones.sword.scale.setScalar(0.0001);
    if (this.unarmed) this.animation.rig.equipped = false;
    this.outfit.apply(this.kind, a);
  }
  equip(weapon: Weapon | null) {
    const { rig } = this.animation;
    const socket = rig.bones.sword;
    if (!weapon) {
      this.unarmed = true;
      rig.equipped = false;
      socket.scale.setScalar(0.0001);
      if (this.held) this.held.visible = false;
      return;
    }
    if (!this.unarmed && this.animation.weapon === weapon) return;
    this.unarmed = false;
    rig.equipped = true;
    this.animation.weapon = weapon;
    if (weapon === 'sword') {
      if (this.held) this.held.visible = false;
      rig.variant(this.costume, (this.styled >> 6) & 3);
      return;
    }
    socket.scale.setScalar(0.0001);
    const source = this.library.getObjectByName(weapon) as Mesh;
    if (!this.held) {
      this.held = new Mesh(source.geometry, this.outfit.material);
      rig.bones.hand1.add(this.held);
      this.held.position.copy(socket.position);
      this.held.receiveShadow = true;
      this.held.castShadow = this.mesh.castShadow;
    } else {
      this.held.visible = true;
      this.held.geometry = source.geometry;
    }
    this.held.quaternion.copy(socket.quaternion);
  }
  tip(out: Vector3) {
    const { rig, weapon } = this.animation;
    const object = weapon === 'sword' ? rig.bones.sword : this.held!;
    if (weapon === 'bow') out.set(0, lengths.bow, 0.186);
    else out.set(0, 0, -lengths[weapon]);
    object.localToWorld(out);
  }
  setLod(shadows: boolean, distant: boolean) {
    this.mesh.geometry = distant ? this.farGeometry : this.localGeometry;
    this.mesh.castShadow = shadows;
    if (this.held) this.held.castShadow = shadows;
  }
  update(motion: Motion, dt: number, detail = 2, player?: Traveller, swing?: Swing) {
    // A hit stop can start on the very frame that crosses contact. Sample the
    // authoritative hand pose before freezing all elapsed-time motion.
    if (dt <= 0 && !swing?.contactPhase) return;
    this.animation.update(motion, dt, detail, player, swing);
    if (this.held?.visible) this.held.quaternion.copy(this.animation.rig.bones.sword.quaternion);
    const state = this.animation.state;
    if (state.events.contact) this.flare = state.motion === 'skill' ? 4.2 : 2.4;
    const intensity = state.motion === 'skill' ? 2.8 : state.motion === 'attack' ? 1.35 : 0;
    this.flare += (intensity - this.flare) * (1 - Math.exp(-dt * 10));
    this.outfit.illuminate(0.92 + 0.17 * Math.sin(state.clock * 3.42) + this.flare, detail);
  }
  dispose() {
    this.live.delete(this);
    this.root.removeFromParent();
    this.mesh.skeleton.dispose();
    this.outfit.material.dispose();
  }
}

export async function loadActors(): Promise<Actors> {
  const scene = await loadLibrary(models.actors, models.companions, models.boss, models.equipment);
  const live = new Set<Actor>();
  const spawn = (kind: RigName, a: Appearance) => new Character(kind, scene, a, live);
  return {
    hero: (appearance) => spawn('aira', appearance),
    creature: (kind) => spawn(kind, normal),
    dispose() {
      for (const actor of live) actor.dispose();
      scene.traverse((obj) => {
        if (obj instanceof Mesh) {
          obj.geometry.dispose();
          obj.material.dispose();
          if (obj instanceof SkinnedMesh) obj.skeleton.dispose();
        }
      });
    },
  };
}
