import * as T from 'three';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { mkdirSync, writeFileSync } from 'node:fs';

// All pieces face +Z. A single atlas-free material per piece: UV carries
// flexibility (meters) and the paint channel used by the landscape shader.
export const glow = 1,
  leaves = 2,
  grass = 3,
  enamel = 4,
  magic = 5,
  silk = 6;
export const pi = Math.PI,
  tau = 2 * pi,
  sin = Math.sin,
  cos = Math.cos;
let seed = 35681;
export const rnd = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296;
export const pick = (a) => a[Math.floor(rnd() * a.length)];
export const tint = (hex, f) => new T.Color(hex).multiplyScalar(f);
const libraries = { landscape: new T.Scene(), buildings: new T.Scene(), regions: new T.Scene() };
const paint = new T.MeshStandardMaterial({ vertexColors: true, roughness: 1, side: T.DoubleSide });
let pos, colors, uv, idx;
export const model = sculpt.bind(null, libraries.landscape);
export const building = sculpt.bind(null, libraries.buildings);
export const regional = sculpt.bind(null, libraries.regions);
function sculpt(scene, name, draw) {
  pos = [];
  colors = [];
  uv = [];
  idx = [];
  draw();
  const geo = new T.BufferGeometry();
  geo.setAttribute('position', new T.Float32BufferAttribute(pos, 3));
  geo.setAttribute('color', new T.Uint8BufferAttribute(colors, 3, true));
  geo.setAttribute('uv', new T.Float32BufferAttribute(uv, 2));
  geo.setIndex(idx);
  geo.computeVertexNormals();
  const mesh = new T.Mesh(geo, paint);
  mesh.name = name;
  scene.add(mesh);
}
export async function exportLibrary() {
  // The exporter uses only the Blob -> ArrayBuffer part of FileReader for GLB.
  globalThis.FileReader ??= class {
    async readAsArrayBuffer(blob) {
      this.result = await blob.arrayBuffer();
      this.onloadend();
    }
  };
  mkdirSync('assets/models', { recursive: true });
  for (const [name, scene] of Object.entries(libraries)) {
    const bytes = await new GLTFExporter().parseAsync(scene, { binary: true });
    writeFileSync(`assets/models/${name}.glb`, new Uint8Array(bytes));
  }
}
const byte = (n) => Math.max(0, Math.min(255, Math.round(n * 255)));
const rgb = new T.Color();
function vert(p, c, motion, channel) {
  pos.push(...p);
  rgb.set(c);
  colors.push(byte(rgb.r), byte(rgb.g), byte(rgb.b));
  uv.push(motion, channel);
}
export function face(points, color, channel = 0, motion = 0) {
  const first = pos.length / 3;
  for (let i = 0; i < points.length; i++) {
    vert(
      points[i],
      Array.isArray(color) ? color[i] : color,
      Array.isArray(motion) ? motion[i] : motion,
      channel,
    );
    if (i >= 2) idx.push(first, first + i - 1, first + i);
  }
}
export function box(x, y, z, w, h, d, c, channel = 0, angle = 0) {
  const u = w / 2,
    v = h / 2,
    s = sin(angle),
    k = cos(angle);
  const p = (a, b, f) => [x + a * k - b * s, y + a * s + b * k, z + (f * d) / 2];
  const front = [p(-u, -v, 1), p(u, -v, 1), p(u, v, 1), p(-u, v, 1)];
  const back = [p(-u, -v, -1), p(u, -v, -1), p(u, v, -1), p(-u, v, -1)];
  face(front, c, channel);
  face([back[3], back[2], back[1], back[0]], c, channel);
  for (let i = 0; i < 4; i++) {
    const j = (i + 1) % 4;
    face([back[i], back[j], front[j], front[i]], i === 0 ? tint(c, 0.68) : c, channel);
  }
}
export function pole(a, b, r, R, c, n = 6, channel = 0) {
  const dir = new T.Vector3().fromArray(b).sub(new T.Vector3().fromArray(a)).normalize();
  const u = new T.Vector3(Math.abs(dir.y) > 0.95 ? 1 : 0, Math.abs(dir.y) > 0.95 ? 0 : 1, 0)
    .cross(dir)
    .normalize();
  const v = dir.clone().cross(u);
  const ring = (p, r) =>
    Array.from({ length: n }, (_, i) =>
      new T.Vector3()
        .fromArray(p)
        .addScaledVector(u, r * cos((i * tau) / n))
        .addScaledVector(v, r * sin((i * tau) / n))
        .toArray(),
    );
  const lo = ring(a, r),
    hi = ring(b, R);
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    face(R ? [lo[i], lo[j], hi[j], hi[i]] : [lo[i], lo[j], b], c, channel);
  }
  if (R) face(hi, c, channel);
}
// Radius profiles support stepped eaves, flared footings and unequal wall depths.
export function turn(x, y, z, profile, n = 10, channel = 0, depth = 1, start = pi / n) {
  let bottom;
  for (const [h, r, c, bend = 0, offset = 0] of profile) {
    const ring = Array.from({ length: n }, (_, i) => [
      x + offset + sin(start + (i * tau) / n) * r,
      y + h,
      z + cos(start + (i * tau) / n) * r * depth,
    ]);
    if (bottom) {
      for (let i = 0; i < n; i++) {
        const j = (i + 1) % n;
        const points = r ? [bottom[i], bottom[j], ring[j], ring[i]] : [bottom[i], bottom[j], ring[i]];
        face(points, c, channel, bend);
      }
    }
    bottom = ring;
  }
}
export function hoop(x, y, z, r, w, c, n = 24, channel = 0) {
  const p = (i, r) => [x + cos((tau * i) / n) * r, y + sin((tau * i) / n) * r, z];
  for (let i = 0; i < n; i++) face([p(i, r), p(i + 1, r), p(i + 1, r - w), p(i, r - w)], c, channel);
}
export function gem(x, y, z, w, h, c, channel = glow) {
  const b = [x, y - h, z],
    t = [x, y + h, z],
    a = [x - w, y, z],
    d = [x + w, y, z],
    m = [x, y, z + w * 0.66];
  face([b, d, m], tint(c, 0.75), channel);
  face([m, d, t], c, channel);
  face([a, m, t], tint(c, 1.35), channel);
  face([a, b, m], c, channel);
}
// Shared-vertex crown with a shaded underside and ragged outer lobes.
export function mass(x, y, z, w, h, d, c, channel = 0, bend = 0, n = 8, rough = 0.16) {
  const base = pos.length / 3,
    offset = rnd() * tau;
  for (let row = 0; row < 5; row++) {
    const edge = row === 0 || row === 4,
      a = ((row - 2) * pi) / 4;
    for (let i = 0; i < (edge ? 1 : n); i++) {
      const radial = cos(a) * (1 + (rnd() - 0.5) * rough * 2),
        theta = offset + (tau * (i + row * 0.36)) / n;
      const shade = (0.5 + row * 0.19) * (0.86 + rnd() * 0.28);
      vert(
        [x + w * radial * sin(theta), y + h * (sin(a) + (rnd() - 0.5) * rough), z + d * radial * cos(theta)],
        tint(c, shade),
        bend,
        channel,
      );
    }
  }
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n,
      a = base + i + 1,
      b = base + j + 1;
    idx.push(base, b, a, a + 2 * n, b + 2 * n, base + 3 * n + 1);
    for (let k = 0; k < 2 * n; k += n) idx.push(a + k, b + k, a + k + n, b + k, b + k + n, a + k + n);
  }
}
