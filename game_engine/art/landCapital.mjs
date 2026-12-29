import {
  building as model,
  box,
  face,
  pole,
  turn,
  gem,
  hoop,
  tint,
  pi,
  tau,
  sin,
  cos,
  glow,
  magic,
  silk,
  leaves,
} from './landform.mjs';

const sides = [-1, 1];
const pearl = 0xfff5d7,
  plaster = 0xffdfac,
  stone = 0xc6b5ac,
  slate = 0x606581,
  night = 0x273455;
const oak = 0x753e41,
  cedar = 0xad6045,
  gold = 0xf8bf57,
  brass = 0xba703a,
  silver = 0xc2e3f2;
const tile = 0x375293,
  jade = 0x147987,
  vine = 0x22715b,
  claret = 0xa33551,
  vermilion = 0xd34f37;
const sky = 0x69deff,
  moon = 0xa0fff4,
  amber = 0xffbb52;

// Flush inlays rather than stacks of boxes for tracery, shutters and signs.
function panel(x, y, z, w, h, color, channel = 0, a = 0) {
  const p = (u, v) => [x + u * cos(a) - v * sin(a), y + u * sin(a) + v * cos(a), z];
  face([p(-w / 2, -h / 2), p(w / 2, -h / 2), p(w / 2, h / 2), p(-w / 2, h / 2)], color, channel);
}
function disc(x, y, z, r, color, channel = 0, n = 12) {
  face(
    Array.from({ length: n }, (_, i) => [x + cos((i * tau) / n) * r, y + sin((i * tau) / n) * r, z]),
    color,
    channel,
  );
}
function lancet(x, y, z, w, h, color, channel = 0) {
  const r = w / 2,
    shoulder = y + h - 0.85 * r;
  face(
    [
      [x - r, y, z],
      [x + r, y, z],
      [x + r, shoulder, z],
      [x, y + h, z],
      [x - r, shoulder, z],
    ],
    color,
    channel,
  );
}
function windowAt(x, y, z, w, h, color = sky) {
  const front = Math.sign(z);
  lancet(x, y, z, w, h, night);
  lancet(x, y + 0.08, z + front * 0.025, w * 0.74, h - 0.2, color, glow);
  panel(x, y + h * 0.42, z + front * 0.054, 0.07, h * 0.82, oak);
  panel(x, y + h * 0.58, z + front * 0.057, w * 0.85, 0.085, oak);
  box(x, y, z, w + 0.14, 0.1, 0.28, brass);
}
function entrance(z, color, size = 1) {
  for (const [w, h, dz, c] of [
    [2.05, 2.98, 0.03, brass],
    [1.81, 2.8, 0.065, night],
    [1.58, 2.61, 0.1, color],
  ])
    lancet(0, 0, z + dz, w * size, h * size, c);
  panel(0, size * 1.28, z + 0.13, 0.06, size * 2.54, night);
  for (const s of sides) {
    for (const y of [0.42, 1.67]) panel(s * 0.57 * size, y * size, z + 0.14, 0.41 * size, 0.09, gold);
    gem(s * 0.16 * size, 1.06 * size, z + 0.15, 0.09, 0.18, amber);
  }
  gem(0, 2.23 * size, z + 0.15, 0.15, 0.23, moon, magic);
}

// Long ridge with flared eaves and a lighter upper tier. The last section
// closes on the ridge, so silhouettes also read from the high gliding camera.
function roof(x, y, z, w, d, h, color) {
  const ring = (a, b, v) => [
    [x - a, y + v, z + b],
    [x + a, y + v, z + b],
    [x + a, y + v, z - b],
    [x - a, y + v, z - b],
  ];
  let lo = ring(w, d, 0);
  for (const [a, b, v, c] of [
    [w, d, 0.12, gold],
    [w * 0.86, d * 0.78, h * 0.23, tint(color, 0.76)],
    [w * 0.69, d * 0.47, h * 0.57, color],
    [w * 0.55, d * 0.07, h, tint(color, 1.21)],
  ]) {
    const hi = ring(a, b, v);
    for (let i = 0; i < 4; i++) {
      const j = (i + 1) % 4;
      face([lo[i], lo[j], hi[j], hi[i]], c);
    }
    lo = hi;
  }
  box(x, y + h, z, w * 1.22, 0.21, d * 0.16, brass);
  for (const s of sides) {
    for (const k of sides) {
      pole(
        [x + s * w, y + 0.12, z + k * d],
        [x + s * w * 0.86, y + h * 0.23, z + k * d * 0.78],
        0.063,
        0.054,
        brass,
        3,
      );
      pole(
        [x + s * w * 0.86, y + h * 0.23, z + k * d * 0.78],
        [x + s * w * 0.55, y + h, z + k * d * 0.07],
        0.054,
        0.037,
        gold,
        3,
      );
    }
  }
}
function hall(w, d, h, rise, color, timber = oak, wall = plaster) {
  box(0, h / 2 - 0.35, 0, w * 2, h + 0.7, d * 2, wall);
  box(0, 0, 0, w * 2 + 0.19, 0.78, d * 2 + 0.19, slate);
  box(0, 0.43, 0, w * 2 + 0.23, 0.13, d * 2 + 0.23, brass);
  box(0, h - 0.11, 0, w * 2 + 0.32, 0.23, d * 2 + 0.32, timber);
  box(0, h, 0, w * 2 + 0.82, 0.1, d * 2 + 0.76, night);
  for (const s of sides) {
    for (const k of sides) box(w * s, h / 2, d * k, 0.21, h, 0.21, timber);
    for (const v of [-1, 0, 1]) {
      const x = w * s,
        z = v * d * 0.57;
      const pane = (dx, a, b, r, c, channel) => {
        const p = (u, y) => [x + s * dx, y, z + s * u];
        face([p(r, a), p(-r, a), p(-r, b), p(0, b + 0.37), p(r, b)], c, channel);
      };
      pane(0.022, 1.03, h - 1, 0.4, night, 0);
      pane(0.047, 1.16, h - 1.12, 0.28, sky, glow);
      box(x, h * 0.51, z, 0.17, 0.13, 0.85, timber);
    }
    windowAt(w * 0.52 * s, 1.17, -d - 0.03, 0.94, h - 1.9);
  }
  roof(0, h, 0, w + 0.42, d + 0.4, rise, color);
}
function streamer(x, y, z, w, h, color) {
  const p = (u, v) => [x + w * u, y - h * v, z + 0.05 * sin(v * pi)];
  for (const s of sides) {
    face([p(0, 1), p(0.5 * s, 0.8), p(0.5 * s, 0), p(0, 0)], color, silk, [0.12, 0.09, 0, 0]);
    face([p(0.43 * s, 0.81), p(0.5 * s, 0.8), p(0.5 * s, 0), p(0.43 * s, 0)], gold, silk, [0.09, 0.09, 0, 0]);
  }
  face(
    [
      [x, y - 0.16 * h, z + 0.09],
      [x - 0.27 * w, y - 0.42 * h, z + 0.09],
      [x, y - 0.7 * h, z + 0.09],
      [x + 0.27 * w, y - 0.42 * h, z + 0.09],
    ],
    pearl,
    silk,
    [0.02, 0.05, 0.08, 0.05],
  );
}
function pinnacle(x, y, z, r, color) {
  turn(
    x,
    y,
    z,
    [
      [0, r],
      [0.13 * r, r * 1.05, gold],
      [0.42 * r, r * 0.74, color],
      [1.84 * r, r * 0.24, color],
      [1.95 * r, r * 0.31, gold],
      [2.67 * r, r * 0.09, brass],
      [3.07 * r, 0, gold],
    ],
    8,
  );
}

model('rampart', () => {
  box(0, 1.42, 0, 6, 4.02, 1, stone);
  box(0, 0.01, 0, 6, 0.86, 1.16, slate);
  box(0, 0.52, 0, 6, 0.16, 1.15, brass);
  box(0, 3.19, 0, 6, 0.24, 1.14, slate);
  box(0, 3.41, 0, 6, 0.21, 1.29, plaster);
  for (const x of [-2.25, -0.75, 0.75, 2.25]) {
    box(x, 3.91, 0, 0.85, 0.85, 1.07, plaster);
    box(x, 4.34, 0, 0.93, 0.13, 1.21, jade);
    lancet(x, 1.93, 0.52, 0.18, 0.91, night);
  }
  for (const x of [-1.5, 1.5]) box(x, 1.84, 0, 0.37, 2.55, 1.17, plaster);
  gem(0, 1.49, 0.53, 0.24, 0.44, gold, 0);
});
model('watchtower', () => {
  turn(
    0,
    0,
    0,
    [
      [-0.91, 1.63],
      [0.44, 1.63, slate],
      [0.65, 1.54, brass],
      [0.76, 1.42, gold],
      [4.64, 1.33, plaster],
      [5.08, 1.78, stone],
      [5.27, 1.79, night],
      [5.43, 1.83, gold],
      [5.53, 1.28, oak],
      [6.51, 1.28, night],
      [6.62, 1.8, brass],
      [6.8, 1.91, gold],
      [7.36, 1.18, jade],
      [8.55, 0.43, tile],
      [8.74, 0.53, gold],
      [9.9, 0, brass],
    ],
    8,
  );
  for (let i = 0; i < 8; i++) {
    const a = (tau * i) / 8;
    const p = (u, y, r) => [sin(a) * r + cos(a) * u, y, cos(a) * r - sin(a) * u];
    face(
      [p(-0.31, 5.57, 1.2), p(0.31, 5.57, 1.2), p(0.31, 6.25, 1.2), p(0, 6.44, 1.2), p(-0.31, 6.25, 1.2)],
      sky,
      glow,
    );
    face([p(-0.11, 2.54, 1.31), p(0.11, 2.54, 1.31), p(0.11, 3.67, 1.31), p(-0.11, 3.67, 1.31)], night);
    pole(p(0.62, 5.45, 1.51), p(0.62, 6.64, 1.51), 0.078, 0.08, oak, 4);
  }
  streamer(0, 4.69, 1.48, 1.11, 2.49, claret);
});
model('royalWing', () => {
  hall(3.23, 2.56, 6.47, 2.19, tile, stone, pearl);
  box(0, 3.26, 0, 6.82, 0.26, 5.46, brass);
  box(0, 3.44, 0, 6.98, 0.11, 5.51, gold);
  for (const x of [-2.27, -0.77, 0.77, 2.27]) {
    windowAt(x, 0.84, 2.63, 0.86, 2.15);
    windowAt(x, 3.88, 2.63, 0.94, 2.18);
  }
  for (const x of [-3, -1.5, 0, 1.5, 3]) {
    box(x, 3.41, 2.69, 0.22, 6, 0.37, plaster);
    box(x, 6.02, 2.71, 0.39, 0.29, 0.47, gold);
  }
  for (const s of sides) {
    streamer(s * 1.5, 5.92, 2.98, 0.81, 3.61, claret);
    pinnacle(s * 1.91, 8.28, 0, 0.84, jade);
  }
  hoop(0, 7.29, 2.64, 0.8, 0.1, gold, 16);
  gem(0, 7.27, 2.65, 0.39, 0.96, moon, magic);
});

function sword(x, y, z, a, h) {
  const p = (u, v) => [x + (u * cos(a) - v * sin(a)) * h, y + (u * sin(a) + v * cos(a)) * h, z];
  for (const s of sides)
    face([p(0, -0.28), p(s * 0.077, -0.28), p(s * 0.064, 0.32), p(0, 0.5)], s > 0 ? silver : pearl);
  pole(p(0, -0.26), p(0, -0.51), 0.038 * h, 0.033 * h, oak, 4);
  pole(p(-0.17, -0.28), p(0.17, -0.28), 0.036 * h, 0.036 * h, gold, 4);
  const [u, v] = p(0, -0.5);
  gem(u, v, z + 0.04, 0.059 * h, 0.07 * h, sky, magic);
}
model('guild', () => {
  hall(2.74, 2.31, 5.82, 2.66, vine);
  box(0, 3.05, 0, 5.69, 0.22, 4.83, oak);
  entrance(2.44, vine);
  for (const s of sides) {
    windowAt(s * 1.82, 0.9, 2.34, 1, 1.76, amber);
    box(s * 1.23, 3, 2.45, 0.21, 5.6, 0.27, oak);
    streamer(s * 1.94, 5.64, 2.56, 1.03, 2.78, vine);
    face(
      [
        [s * 1.66, 5.7, 2.59],
        [0, 7.15, 2.59],
        [0, 7.15, 0.93],
        [s * 1.66, 5.7, 1.71],
      ],
      vine,
    );
    box(s * 0.82, 6.42, 2.62, 2.35, 0.19, 0.28, brass, 0, -s * 0.72);
  }
  lancet(0, 3.12, 2.51, 3.32, 3.99, oak);
  lancet(0, 3.24, 2.54, 2.94, 3.63, jade);
  hoop(0, 4.86, 2.58, 1.03, 0.076, gold, 16);
  for (const s of sides) sword(0, 4.89, 2.63 + s * 0.03, s * 0.76, 2.37);
  gem(0, 4.77, 2.69, 0.36, 0.71, gold, 0);
  gem(0, 4.78, 2.87, 0.17, 0.36, moon, magic);
});
model('cathedral', () => {
  hall(2.66, 2.47, 7.75, 3.28, tile, stone, pearl);
  entrance(2.61, tile, 1.21);
  for (const s of sides) {
    const x = s * 2.08;
    box(x, 4.51, 2.32, 1.16, 9.12, 1.09, plaster);
    for (const y of [0.51, 4.48, 7.44, 8.77]) box(x, y, 2.32, 1.27, 0.21, 1.21, brass);
    windowAt(x, 1.09, 2.89, 0.76, 2.95);
    windowAt(x, 5.01, 2.89, 0.76, 1.98);
    windowAt(x, 7.69, 2.89, 0.72, 0.91, amber);
    pinnacle(x, 9, 2.32, 1.16, jade);
  }
  // A radial leaded rose: alternating turquoise and coral petals, each with
  // a pointed tip and its own small outer oculus.
  const y = 5.65;
  disc(0, y, 2.52, 1.51, night, 0, 24);
  hoop(0, y, 2.56, 1.52, 0.105, gold, 24);
  for (let i = 0; i < 10; i++) {
    const a = (tau * i) / 10;
    const p = (r, u) => [cos(a) * r - sin(a) * u, y + sin(a) * r + cos(a) * u, 2.59];
    face([p(0.19, 0), p(0.72, -0.19), p(1.22, 0), p(0.72, 0.19)], i % 2 ? sky : 0xff7269, magic);
    disc(1.2 * cos(a + pi / 10), y + 1.2 * sin(a + pi / 10), 2.59, 0.11, amber, magic, 6);
  }
  disc(0, y, 2.6, 0.27, gold);
  gem(0, y, 2.62, 0.13, 0.22, pearl, magic);
  pinnacle(0, 10.58, 0, 0.68, tile);
});
model('archive', () => {
  hall(2.54, 2.28, 5.38, 1.52, claret);
  entrance(2.35, oak);
  for (const s of sides) {
    panel(1.74 * s, 2.62, 2.32, 1.21, 3.94, night);
    for (let i = 0; i < 4; i++) {
      const y = 0.7 + i * 0.92;
      for (let j = 0; j < 5; j++) {
        const h = 0.51 + 0.08 * ((i + 2 * j) % 4);
        panel(
          1.74 * s + 0.21 * (j - 2),
          y + h / 2,
          2.37,
          0.17,
          h,
          [jade, cedar, claret, plaster, tile][(i + j) % 5],
        );
      }
      box(1.74 * s, y, 2.37, 1.27, 0.09, 0.27, oak);
    }
    const p = (u, v, z) => [s * u, 4 + v, z];
    face([p(0, -0.52, 2.37), p(0.89, -0.37, 2.37), p(0.89, 0.49, 2.37), p(0, 0.29, 2.37)], claret);
    face([p(0, -0.36, 2.41), p(0.74, -0.21, 2.4), p(0.74, 0.42, 2.4), p(0, 0.23, 2.41)], pearl);
    for (const v of [3.91, 4.1]) panel(0.37 * s, v, 2.44, 0.48, 0.06, brass, 0, s * 0.19);
  }
  turn(
    0,
    6.1,
    0,
    [
      [0, 1.47],
      [0.63, 1.52, oak],
      [0.78, 1.6, gold],
      [1.54, 1.39, jade],
      [2.03, 0.94, jade],
      [2.34, 0.28, tile],
      [2.5, 0.33, gold],
      [2.85, 0, brass],
    ],
    12,
  );
  hoop(0, 7.58, 1.57, 1.11, 0.07, gold, 20, magic);
  gem(0, 7.58, 1.61, 0.43, 0.86, moon, magic);
});
model('tavern', () => {
  hall(2.03, 2.11, 4.43, 2.19, vermilion);
  entrance(2.26, claret);
  box(-1.32, 5.44, -0.65, 0.61, 2.47, 0.65, oak);
  box(-1.32, 6.73, -0.65, 0.82, 0.23, 0.84, brass);
  for (const s of sides) {
    windowAt(s * 1.47, 0.95, 2.14, 0.76, 1.35, amber);
    pole([s * 1.89, 2.09, 2.19], [s * 1.89, 2.56, 3.23], 0.061, 0.06, oak, 4);
  }
  for (let i = 0; i < 9; i++) {
    const x = (i - 4) * 0.47,
      c = i % 2 ? pearl : vermilion;
    face(
      [
        [x - 0.235, 2.61, 3.26],
        [x + 0.235, 2.61, 3.26],
        [x + 0.235, 3.15, 2.14],
        [x - 0.235, 3.15, 2.14],
      ],
      c,
    );
    face(
      [
        [x - 0.235, 2.61, 3.26],
        [x - 0.2, 2.39, 3.29],
        [x, 2.32, 3.3],
        [x + 0.2, 2.39, 3.29],
        [x + 0.235, 2.61, 3.26],
      ],
      c,
      silk,
      [0, 0.05, 0.08, 0.05, 0],
    );
  }
  panel(0, 3.75, 2.19, 2.79, 1.11, oak);
  hoop(0.71, 3.69, 2.27, 0.2, 0.07, gold, 10);
  panel(0.47, 3.67, 2.31, 0.43, 0.56, amber, glow);
  panel(0.47, 3.99, 2.32, 0.52, 0.16, pearl);
  face(
    [
      [-1.07, 3.73, 2.27],
      [0.02, 3.73, 2.27],
      [-0.24, 3.41, 2.27],
      [-0.81, 3.41, 2.27],
    ],
    gold,
  );
  for (const x of [-0.76, -0.52, -0.28]) panel(x, 3.98, 2.33, 0.066, 0.29, pearl, 0, -0.27);
});
model('forgeHall', () => {
  hall(2.16, 2.2, 3.87, 1.78, night, slate, stone);
  for (const s of sides) {
    const x = 1.54 * s;
    box(x, 4.28, -0.86, 0.83, 4.88, 0.93, slate);
    for (const y of [5.35, 6.38, 6.84]) box(x, y, -0.86, 0.97, 0.24, 1.06, brass);
    turn(
      x,
      6.98,
      -0.86,
      [
        [0, 0.43],
        [0.32, 0.36, night],
        [0.49, 0.44, oak],
        [0.51, 0, night],
      ],
      8,
    );
    box(x, 1.75, 2.32, 0.48, 3.5, 0.52, slate);
    box(x, 2.99, 2.34, 0.61, 0.24, 0.63, brass);
  }
  lancet(0, 0.29, 2.33, 2.93, 3.31, brass);
  lancet(0, 0.29, 2.36, 2.58, 2.98, night);
  lancet(0, 0.49, 2.41, 2.15, 2.31, 0x972d25, magic);
  for (let i = -3; i <= 3; i++) {
    const x = 0.29 * i,
      h = i % 2 ? 1.11 : 1.57;
    face(
      [
        [x - 0.21, 0.69, 2.45],
        [x + 0.21, 0.69, 2.45],
        [x + 0.09, h + 0.47, 2.45],
      ],
      [amber, 0xffce67, 0xfa5023],
      magic,
      [0, 0, 0.1],
    );
  }
  box(0, 0.42, 2.36, 2.81, 0.86, 0.59, slate);
  box(0, 0.91, 2.38, 2.95, 0.17, 0.67, night);
  for (let i = -2; i <= 2; i++) box(0.41 * i, 1.32, 2.53, 0.06, 0.74, 0.06, night);
  panel(0, 3.82, 2.61, 2.51, 0.97, oak);
  panel(0, 3.85, 2.65, 1.27, 0.13, gold, 0, 0.54);
  panel(0.45, 4.09, 2.69, 0.39, 0.65, silver, 0, 0.54);
});
model('armory', () => {
  hall(2.47, 2.23, 4.61, 2.39, tile);
  entrance(2.34, tile);
  for (const s of sides) {
    const x = s * 1.69;
    panel(x, 1.85, 2.29, 1.27, 2.66, night);
    box(x, 0.76, 2.39, 1.3, 0.36, 0.43, oak);
    for (let i = -1; i <= 1; i++) sword(x + i * 0.33, 1.94, 2.42, i * -0.12, 1.85 - Math.abs(i) * 0.37);
    streamer(x, 4.38, 2.35, 1.09, 1.14, tile);
  }
  disc(0, 3.8, 2.31, 0.76, night);
  hoop(0, 3.8, 2.34, 0.76, 0.07, gold, 12);
  sword(0, 3.83, 2.38, 0, 1.32);
});

model('fountain', () => {
  // Two continuous water surfaces and six knuckled spillways use the same
  // animated paint as the palace gem, with only the free water bending.
  turn(
    0,
    0,
    0,
    [
      [-0.41, 1.78],
      [0.12, 1.78, slate],
      [0.21, 1.68, stone],
      [0.47, 1.72, pearl],
      [0.54, 1.79, brass],
      [0.63, 1.79, gold],
      [0.65, 1.55, plaster],
      [0.35, 1.48, jade],
    ],
    16,
  );
  turn(
    0,
    0,
    0,
    [
      [0.54, 1.56],
      [0.53, 1.33, 0x61e1eb],
      [0.54, 0, 0x1b98bd],
    ],
    16,
    magic,
  );
  turn(
    0,
    0,
    0,
    [
      [0.44, 0.58],
      [0.79, 0.42, plaster],
      [0.97, 0.31, gold],
      [1.43, 0.22, jade],
      [1.58, 0.53, brass],
      [1.83, 0.78, plaster],
      [1.92, 0.82, gold],
      [1.95, 0.64, pearl],
    ],
    12,
  );
  turn(
    0,
    0,
    0,
    [
      [1.94, 0.67],
      [1.96, 0, sky],
    ],
    12,
    magic,
  );
  for (let i = 0; i < 6; i++) {
    const a = (tau * i) / 6;
    const p = (r, y, u) => [sin(a) * r + cos(a) * u, y, cos(a) * r - sin(a) * u];
    const arc = (t, u) => p(0.6 + 0.71 * t, 1.95 + 0.84 * t - 2.26 * t * t, u * (0.061 + 0.033 * t));
    for (let j = 0; j < 5; j++) {
      const t = j / 5,
        v = (j + 1) / 5;
      const drift = t * 0.054,
        bend = v * 0.054;
      face([arc(t, -1), arc(v, -1), arc(v, 1), arc(t, 1)], [moon, sky, sky, moon], magic, [
        drift,
        bend,
        bend,
        drift,
      ]);
    }
    for (let j = 0; j < 3; j++) {
      const [x, y, z] = p(1.32 + j * 0.057, 0.59 + 0.098 * (j % 2), 0.15 * (j - 1));
      gem(x, y, z, 0.047, 0.083, moon, magic);
    }
    pole(p(0.14, 1.94, 0), p(0.37, 2.57, 0), 0.094, 0, gold, 4);
  }
  turn(
    0,
    0,
    0,
    [
      [1.98, 0.05],
      [2.66, 0.28, 0x21b7dc],
      [3.28, 0, moon],
    ],
    6,
    magic,
  );
  for (const [r, w, c] of [
    [2.03, 0.16, brass],
    [2.33, 0.25, tile],
    [2.42, 0.06, gold],
  ])
    turn(
      0,
      0,
      0,
      [
        [0.028, r],
        [0.03, r - w, c],
      ],
      24,
    );
});
model('canalBridge', () => {
  // Flush deck running east–west, with the spill pools terminating under both
  // parapets. The walking plane is never more than a boot sole below a paver.
  for (let i = -4; i <= 4; i++) box(i * 0.59, -0.12, 0, 0.58, 0.34, 4.32, i % 2 ? stone : plaster);
  for (const s of sides) box(0, 0.14, 2.17 * s, 5.38, 0.34, 0.31, slate);
  for (const s of sides) {
    const z = s * 2.18;
    box(0, -0.12, s * 3.88, 4.49, 0.33, 3.3, jade);
    face(
      [
        [-2.1, 0.08, s * 2.21],
        [2.1, 0.08, s * 2.21],
        [2.1, 0.08, s * 5.46],
        [-2.1, 0.08, s * 5.46],
      ],
      [0x167aab, 0x1790bd, 0x4dded6, 0x27bbca],
      magic,
    );
    for (let j = 0; j < 7; j++) {
      const x = 1.5 * sin(j * 7),
        v = s * (2.67 + j * 0.39);
      face(
        [
          [x - 0.34, 0.095, v],
          [x, 0.102, v + 0.04],
          [x + 0.47, 0.095, v],
          [x, 0.102, v - 0.06],
        ],
        moon,
        magic,
        0.068,
      );
    }
    box(0, 0.09, s * 5.43, 4.52, 0.48, 0.29, stone);
    for (const k of sides) {
      box(k * 2.12, 0.09, s * 3.78, 0.26, 0.48, 3.28, stone);
      box(k * 1.23, 0.85, z, 2.63, 0.15, 0.24, oak, 0, -k * 0.14);
      box(k * 1.23, 0.95, z, 2.63, 0.07, 0.25, gold, 0, -k * 0.14);
    }
    for (let j = -3; j <= 3; j++) {
      const h = 1.18 - 0.11 * Math.abs(j),
        x = 0.84 * j;
      box(x, h / 2, z, 0.18, h, 0.28, oak);
      if (j % 3 === 0) {
        box(x, h, z, 0.29, 0.19, 0.33, brass);
        gem(x, h + 0.16, z, 0.11, 0.19, amber);
      }
    }
  }
});
model('roseBed', () => {
  box(0, -0.07, 0, 3.7, 0.77, 1.1, stone);
  box(0, 0.32, 0, 3.77, 0.12, 1.15, plaster);
  box(0, 0.39, 0, 3.54, 0.11, 0.91, vine);
  for (let i = -5; i <= 5; i++) {
    const x = i * 0.31,
      z = sin(i * 5) * 0.25,
      h = 0.7 + 0.1 * cos(i * 3);
    for (const s of sides) {
      face(
        [
          [x, 0.4, z - 0.14],
          [x + s * 0.31, h - 0.06, z],
          [x, 0.45, z + 0.19],
        ],
        0x60ae50,
        leaves,
        [0, 0.078, 0],
      );
      face(
        [
          [x, 0.43, z - 0.12],
          [x + 0.14, h - 0.13, z],
          [x, h + 0.05, z + s * 0.11],
          [x - 0.14, h - 0.13, z],
        ],
        i % 3 === 0 ? 0xffca51 : i % 2 ? 0xec5168 : 0xff99aa,
        0,
        [0, 0.03, 0.041, 0.03],
      );
    }
  }
});
model('sunOrange', () => {
  turn(
    0,
    0,
    0,
    [
      [-0.26, 0.53],
      [0.2, 0.54, slate],
      [0.27, 0.57, gold],
      [0.69, 0.66, plaster],
      [0.76, 0.71, brass],
      [0.84, 0.69, gold],
      [0.85, 0, oak],
    ],
    8,
  );
  pole([0, 0.83, 0], [0, 2.38, 0], 0.16, 0.085, oak, 6);
  for (let i = 0; i < 4; i++) {
    const a = (i * pi) / 2,
      x = sin(a) * 0.58,
      z = cos(a) * 0.58,
      y = 1.87 + i * 0.13;
    pole([0, 1.25 + i * 0.12, 0], [x, y, z], 0.073, 0.039, cedar, 4);
    turn(
      x,
      y,
      z,
      [
        [-0.23, 0.16],
        [0.04, 0.57, vine, 0.024],
        [0.39, 0.49, 0x51a656, 0.044],
        [0.58, 0, 0xa0cf51, 0.055],
      ],
      7,
      leaves,
    );
    for (const s of sides) {
      const u = x * 1.61 + s * z * 0.43,
        v = z * 1.61 - s * x * 0.43;
      turn(
        u,
        y,
        v,
        [
          [-0.07, 0.04],
          [0.07, 0.139, vermilion, 0.035],
          [0.21, 0, amber, 0.05],
        ],
        5,
      );
    }
  }
  turn(
    0,
    2.43,
    0,
    [
      [-0.22, 0.48],
      [0.27, 0.86, vine, 0.039],
      [0.65, 0.65, 0x70b947, 0.069],
      [0.81, 0, 0xa5d348, 0.08],
    ],
    8,
    leaves,
  );
});
model('spiceBooth', () => {
  box(0, 0.33, 0.48, 3.45, 1.02, 1.15, oak);
  box(0, 0.87, 0.48, 3.66, 0.13, 1.29, cedar);
  for (const s of sides) {
    box(1.63 * s, 1.34, -0.84, 0.16, 3.46, 0.16, oak);
    box(1.63 * s, 1.09, 0.91, 0.16, 2.72, 0.16, oak);
    pole([1.63 * s, 2.39, 1.27], [1.63 * s, 3.03, -0.94], 0.069, 0.069, brass, 4);
    streamer(s * 1.27, 2.33, 1.18, 0.5, 0.79, jade);
  }
  box(0, 2.38, 1.22, 3.81, 0.11, 0.15, gold);
  for (let i = -3; i <= 3; i++) {
    const x = i * 0.54,
      c = i % 2 ? jade : tile;
    face(
      [
        [x - 0.27, 2.43, 1.24],
        [x + 0.27, 2.43, 1.24],
        [x + 0.27, 2.56, 0.3],
        [x - 0.27, 2.56, 0.3],
      ],
      c,
    );
    face(
      [
        [x - 0.27, 2.56, 0.3],
        [x + 0.27, 2.56, 0.3],
        [x + 0.27, 3.07, -0.97],
        [x - 0.27, 3.07, -0.97],
      ],
      tint(c, 1.22),
    );
    gem(x, 2.27, 1.25, 0.082, 0.14, amber);
    if (Math.abs(i) < 3) {
      const hue = [vermilion, amber, vine, plaster, claret][i + 2];
      turn(
        x,
        0.91,
        0.66,
        [
          [0, 0.18],
          [0.19, 0.26, plaster],
          [0.25, 0.24, brass],
          [0.27, 0.21, gold],
          [0.49 - 0.055 * Math.abs(i), 0, hue],
        ],
        7,
      );
    }
  }
  for (const s of sides) {
    turn(
      0.76 * s,
      0.88,
      -0.03,
      [
        [0, 0.21],
        [0.29, 0.32, jade],
        [0.57, 0.27, tile],
        [0.72, 0.13, jade],
        [0.81, 0.16, gold],
        [0.83, 0, night],
      ],
      7,
    );
  }
});
model('bench', () => {
  for (const s of sides) {
    box(s * 0.81, 0.14, 0, 0.15, 0.71, 0.62, slate);
    box(s * 0.81, 0.61, -0.26, 0.12, 0.69, 0.12, brass);
  }
  box(0, 0.49, 0, 2.12, 0.14, 0.65, cedar);
  box(0, 0.86, -0.29, 2.12, 0.21, 0.12, oak);
});
model('festoon', () => {
  const p = (u, v = 0) => [9.72 * u, 1.03 * u * u - v, 0.19 * sin(4 * u)];
  for (let i = -8; i < 8; i++) {
    const u = i / 8,
      v = (i + 1) / 8;
    pole(p(u), p(v), 0.027, 0.027, oak, 3);
    face(
      [p(u + 0.009), p((u + v) / 2, i % 2 ? 0.81 : 0.6), p(v - 0.009)],
      [claret, amber, jade, pearl][(i + 8) % 4],
      silk,
      [0, 0.21, 0],
    );
    if (i % 2 === 0) {
      const [x, y, z] = p(u, 0.12);
      gem(x, y, z, 0.11, 0.18, amber);
    }
  }
});
