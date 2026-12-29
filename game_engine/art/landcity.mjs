import {
  building as model,
  tau,
  pi,
  sin,
  cos,
  rnd,
  tint,
  face,
  box,
  turn,
  pole,
  gem,
  hoop,
  mass,
  glow,
  enamel,
  silk,
  magic,
} from './landform.mjs';

const chalk = 0xffecbe,
  cream = 0xfff5dc,
  wood = 0x824748,
  trim = 0x542f40,
  ink = 0x283859,
  gold = 0xf7b952,
  brass = 0xbe6743;
const teal = 0x187489,
  lapis = 0x385997,
  red = 0xc34848,
  windowLight = 0x6cdbed;
const sides = [-1, 1];
function arch(x, y, z, r, h, c, channel = 0) {
  const p = [
    [x - r, y, z],
    [x + r, y, z],
  ];
  for (let i = 0; i <= 8; i++) p.push([x + r * cos((i * pi) / 8), y + h + r * sin((i * pi) / 8), z]);
  face(p, c, channel);
}
function windowAt(x, y, z, s = 1) {
  arch(x, y - 0.11 * s, z, 0.47 * s, 0.9 * s, wood);
  arch(x, y, z + 0.018, 0.36 * s, 0.82 * s, ink);
  arch(x, y + 0.055 * s, z + 0.03, 0.3 * s, 0.74 * s, windowLight, glow);
  box(x, y + 0.48 * s, z + 0.06, 0.06 * s, 1.08 * s, 0.065, trim);
  box(x, y + 0.68 * s, z + 0.065, 0.7 * s, 0.065 * s, 0.075, trim);
  box(x, y - 0.085 * s, z, 0.98 * s, 0.14 * s, 0.32, brass);
}
function flutter(x, y, z, w, h, c) {
  const stripe = (u, v, color) => {
    const p = (a, b) => [x + w * a, y - h * b, z + 0.08 * cos(a * 5) + 0.06 * sin(4 * b)];
    for (let i = 0; i < 6; i++) {
      const a = i / 7,
        b = (i + 1) / 7;
      face([p(u, b), p(v, b), p(v, a), p(u, a)], color, silk, [b * 0.38, b * 0.38, a * 0.38, a * 0.38]);
    }
    const v1 = 1 - 0.27 * Math.abs(u),
      v2 = 1 - 0.27 * Math.abs(v);
    face([p(u, v1), p(v, v2), p(v, 6 / 7), p(u, 6 / 7)], color, silk, 0.34);
  };
  stripe(-0.5, -0.43, gold);
  stripe(-0.43, 0, c);
  stripe(0, 0.43, c);
  stripe(0.43, 0.5, gold);
  const star = (r, k, dy) => [x + w * r, y - h * (0.39 + k), z + 0.16 + dy];
  for (const sign of sides) {
    face(
      [star(0, -0.23, 0), star(0.26 * sign, 0, 0), star(0, 0.23, 0), star(0.1 * sign, 0, 0.01)],
      cream,
      silk,
      [0.06, 0.15, 0.23, 0.15],
    );
  }
}
function spire(x, y, z, s, hue) {
  turn(
    x,
    y,
    z,
    [
      [0, s],
      [0.18 * s, 1.14 * s, brass],
      [0.38 * s, 1.24 * s, gold],
      [0.68 * s, 0.98 * s, hue],
      [1.6 * s, 0.58 * s, hue],
      [2.65 * s, 0.23 * s, tint(hue, 1.25)],
      [2.68 * s, 0.3 * s, gold],
      [3.35 * s, 0.08 * s, brass],
      [3.95 * s, 0, gold],
    ],
    10,
  );
  for (let j = 0; j < 5; j++) {
    const t = (tau * j) / 5 + pi / 10,
      u = sin(t) * s,
      v = cos(t) * s;
    pole(
      [x + u * 1.245, y + 0.38 * s, z + v * 1.245],
      [x + u * 0.57, y + 1.61 * s, z + v * 0.57],
      s * 0.031,
      s * 0.018,
      gold,
      3,
    );
  }
}
function tower(x, y, z, r, h, roof) {
  turn(
    x,
    y,
    z,
    [
      [-1, r * 1.1],
      [0.22, r * 1.1, ink],
      [0.4, r * 1.12, gold],
      [0.73, r, chalk],
      [h * 0.57, r, chalk],
      [h * 0.59, r * 1.05, brass],
      [h * 0.61, r * 0.94, gold],
      [h - 0.6 * r, r * 0.94, cream],
      [h - 0.35 * r, r * 1.12, brass],
      [h - 0.23 * r, r * 1.12, gold],
      [h, r * 0.95, ink],
    ],
    12,
  );
  for (let j = 0; j < 6; j++) {
    const a = (tau * j) / 6,
      p = (u, v, d) => [x + r * (sin(a) * d + cos(a) * u), y + v, z + r * (cos(a) * d - sin(a) * u)];
    const f = (w, v, b, d, c, k) =>
      face([p(-w, b, d), p(w, b, d), p(w, v, d), p(0, v + 0.3 * r, d), p(-w, v, d)], c, k);
    f(0.17, h - 0.89 * r, h * 0.65, 0.927, ink, 0);
    f(0.09, h - 0.94 * r, h * 0.66, 0.94, windowLight, glow);
    pole(p(0.255, 0.1, 0.99), p(0.255, h - 0.33 * r, 0.99), 0.078 * r, 0.046 * r, chalk, 4);
  }
  spire(x, y + h, z, r, roof);
}
model('belfry', () => tower(0, 0, 0, 1.62, 6.8, lapis));
model('mill', () => {
  turn(
    0,
    0,
    0,
    [
      [-1.7, 1.91],
      [0.23, 1.86, wood],
      [0.66, 1.86, brass],
      [0.76, 1.8, trim],
      [4.51, 1.25, chalk],
      [4.68, 1.39, wood],
      [4.86, 1.4, brass],
      [6.13, 1.32, cream],
      [6.25, 1.5, wood],
      [6.33, 1.65, brass],
      [6.54, 1.74, red],
      [7.51, 0.92, red],
      [8.06, 0.24, 0xf16a45],
      [8.47, 0, gold],
    ],
    12,
  );
  arch(0, 0, 1.81, 0.75, 1.36, wood);
  arch(0, 0, 1.84, 0.6, 1.37, trim);
  gem(0, 1.3, 1.89, 0.32, 0.51, gold);
  windowAt(0, 3.1, 1.51, 0.79);
  for (let i = 0; i < 12; i++) {
    const a = (tau * (i + 0.5)) / 12;
    pole([1.82 * cos(a), 0.51, 1.82 * sin(a)], [1.26 * cos(a), 4.61, 1.26 * sin(a)], 0.068, 0.078, wood, 4);
    pole([1.68 * cos(a), 6.57, 1.68 * sin(a)], [0.24 * cos(a), 8.02, 0.24 * sin(a)], 0.051, 0.032, brass, 4);
  }
  pole([0, 5.66, 1.21], [0, 5.66, 2.02], 0.38, 0.32, wood, 9);
});
model('sails', () => {
  // Local XY rotor; channel seven rotates rigidly around this mesh's pivot.
  for (let i = 0; i < 4; i++) {
    const a = (i * pi) / 2,
      p = (r, t, z) => [cos(a) * r - sin(a) * t, sin(a) * r + cos(a) * t, z];
    const strip = (r, s, u, v, z, c) => face([p(r, u, z), p(s, u, z), p(s, v, z), p(r, v, z)], c, 7);
    strip(0, 4.25, -0.074, 0.074, 0.01, wood);
    strip(1.62, 4.23, -0.86, -0.78, 0.02, brass);
    for (let j = 0; j < 5; j++) {
      const r = 1.64 + j * 0.51;
      strip(r, r + 0.48, -0.79, -0.04, 0, j === 4 ? red : cream);
      strip(r - 0.05, r, -0.96, 0.17, 0.03, wood);
    }
    strip(4.13, 4.24, -0.95, 0.14, 0.04, brass);
  }
  hoop(0, 0, 0.14, 0.42, 0.21, gold, 12, 7);
  gem(0, 0, 0.21, 0.27, 0.37, red, 7);
});
model('sundial', () => {
  turn(
    0,
    0,
    0,
    [
      [-1, 5.6],
      [0.7, 5.6, ink],
      [0.85, 5.62, gold],
      [1.3, 5.2, brass],
      [7.4, 5.2, chalk],
      [7.7, 5.46, brass],
      [8, 5.55, gold],
      [8.25, 5.85, ink],
      [11.3, 3, teal],
      [11.55, 3.04, gold],
      [11.72, 0, gold],
    ],
    14,
  );
  arch(0, 0.1, 5.12, 1.85, 3, brass);
  arch(0, 0.1, 5.17, 1.56, 2.95, ink);
  arch(0, 0.1, 5.22, 1.35, 2.8, teal);
  for (const s of sides) {
    tower(4.1 * s, 0, 1.55, 1.46, 11, lapis);
    tower(3.05 * s, 8, -1.45, 1.09, 8.9, teal);
    flutter(s * 2.65, 7.62, 5, 1.05, 4.5, red);
    box(s * 0.57, 1.85, 5.31, 0.93, 3.3, 0.08, ink);
    gem(s * 0.59, 2.2, 5.41, 0.26, 0.84, gold);
  }
  tower(0, 8, 0, 2.64, 11.4, lapis);
  for (let i = 0; i < 4; i++) {
    const a = (tau * i) / 4;
    turn(
      sin(a) * 2.3,
      16.4,
      cos(a) * 2.3,
      [
        [0, 0.28],
        [1.9, 0.42, chalk],
        [2, 0.55, gold],
        [4, 0, teal],
      ],
      7,
    );
  }
  for (const [r, w, col] of [
    [3.9, 0.19, brass],
    [3.76, 0.1, gold],
    [3.38, 0.06, gold],
    [1.84, 0.25, gold],
    [1.56, 0.1, cream],
  ])
    hoop(0, 14, 2.94, r, w, col, 32, magic);
  for (let i = 0; i < 12; i++) {
    const a = (tau * i) / 12;
    box(sin(a) * 3.53, 14 + cos(a) * 3.53, 3, 0.18, i % 3 === 0 ? 1.92 : 0.55, 0.22, gold, magic, -a);
  }
  gem(0, 14, 3.1, 0.97, 2.55, windowLight, magic);
  gem(0, 14, 3.7, 0.38, 1.12, cream);
  hoop(0, 28.2, 0, 1.32, 0.11, gold, 22, magic);
  gem(0, 28.35, 0, 0.48, 1.23, cream, magic);
});
model('archway', () => {
  for (const s of sides) {
    const x = 4.55 * s;
    box(x, 2.83, 0, 1.42, 6.85, 2.2, chalk);
    for (const y of [0.32, 3.44, 5.88]) box(x, y, 0, 1.63, 0.28, 2.42, brass);
    box(x, 3.81, 0, 1.58, 0.18, 2.36, gold);
    box(x, 6.3, 0, 1.96, 0.25, 2.68, ink);
    spire(x, 6.4, 0, 1.12, teal);
    flutter(x, 5.7, 1.28, 1, 3.46, red);
  }
  const archPoint = (a, r, d) => [cos(a) * r, 3.42 + sin(a) * r * 0.74, d];
  for (let i = 0; i < 16; i++) {
    const a = (i * pi) / 16,
      b = a + pi / 16;
    for (const [r, t, d, col] of [
      [3.81, 4, 1.1, gold],
      [4, 4.8, 1, i % 2 === 0 ? chalk : cream],
      [4.8, 5.07, 1.15, brass],
    ]) {
      const p = (a, r) => archPoint(a, r, d),
        q = (a, r) => archPoint(a, r, -d);
      face([p(a, r), p(a, t), p(b, t), p(b, r)], col);
      face([q(a, r), q(b, r), q(b, t), q(a, t)], col);
    }
    for (const r of [3.81, 5.07])
      face(
        [archPoint(a, r, 1.12), archPoint(b, r, 1.12), archPoint(b, r, -1.12), archPoint(a, r, -1.12)],
        r < 4 ? wood : teal,
      );
  }
  gem(0, 6.7, 1.25, 0.74, 1.45, gold);
  gem(0, 6.64, 1.57, 0.44, 0.97, windowLight, magic);
});
function cottage(h, roof, channel, detail) {
  const w = 2.35,
    d = 2.12;
  box(0, h / 2 - 0.37, 0, 2 * w, h + 0.74, 2 * d, chalk);
  box(0, 0.08, 0, 4.92, 0.59, 4.48, trim);
  box(0, 0.44, 0, 4.98, 0.19, 4.56, brass);
  for (const x of sides) for (const z of sides) box(w * x, h / 2, d * z, 0.21, h, 0.22, wood);
  for (const s of sides) {
    face(
      [
        [-w, h - 0.05, s * d],
        [w, h - 0.05, s * d],
        [0, h + 2.24, s * d],
      ],
      cream,
    );
    for (const [u, v, y, width, c] of [
      [0, 1.36, 2.4, 0.15, tint(roof, 1.16)],
      [1.36, 2.16, 1.04, 0.12, roof],
      [2.16, 2.88, 0.24, 0.2, tint(roof, 0.85)],
    ]) {
      const edge = (x, f) => [s * x, h + y - x + u, f * 2.72];
      face([edge(u, 1), edge(v, 1), edge(v, -1), edge(u, -1)], c, channel);
      for (const z of sides)
        box(
          s * 0.5 * (u + v),
          h + y - 0.5 * (v - u),
          2.72 * z,
          Math.SQRT2 * (v - u) + 0.05,
          width,
          0.17,
          brass,
          0,
          (-s * pi) / 4,
        );
    }
    box(s * 2.85, h - 0.44, 0, 0.26, 0.28, 5.72, wood);
    box(s * 2.85, h - 0.29, 0, 0.28, 0.08, 5.84, gold);
    if (detail) {
      for (let i = 1; i < 8; i++) {
        const k = i * 0.351;
        box(
          s * k,
          h + 2.45 - k,
          0,
          0.09,
          0.09,
          5.57,
          i % 2 === 0 ? tint(roof, 0.74) : tint(roof, 1.22),
          channel,
          (-s * pi) / 4,
        );
      }
      for (const z of [-1.52, 0, 1.52]) {
        box(s * w, 1.66, z, 0.2, 1.45, 0.86, trim);
        box(s * (w + 0.11), 1.68, z, 0.07, 1.23, 0.65, windowLight, glow);
        box(s * (w + 0.16), 1.65, z, 0.07, 0.09, 0.8, wood);
      }
      windowAt(s * 1.53, 0.99, d + 0.04, 0.85);
    }
  }
  box(0, h + 2.43, 0, 0.3, 0.28, 5.98, brass);
  box(0, h - 0.08, 0, 4.98, 0.23, 4.58, wood);
  box(1.3, h + 1.19, -0.87, 0.65, 2.91, 0.84, wood);
  box(1.3, h + 2.59, -0.87, 0.83, 0.29, 1, brass);
  arch(0, 0.06, 2.3, 0.83, 1.54, cream);
  arch(0, 0.06, 2.36, 0.73, 1.51, wood);
  arch(0, 0.06, 2.4, 0.61, 1.49, trim);
  gem(0, 1.47, 2.43, 0.36, 0.5, windowLight, glow);
  box(0, 0.1, 2.53, 1.86, 0.22, 0.83, wood);
  windowAt(0, h + 0.12, d + 0.04, 0.81);
  if (h > 4) {
    box(0, 2.72, 0, 4.97, 0.23, 4.6, wood);
    for (const x of [-1.65, 0, 1.65]) windowAt(x, 3.22, d + 0.05, 1);
    box(0, 2.8, 2.58, 4.82, 0.16, 1, brass);
    box(0, 3.54, 3, 4.76, 0.09, 0.11, wood);
    for (let i = -5; i <= 5; i++) box(i * 0.45, 3.18, 3, 0.07, 0.74, 0.07, wood);
  }
}
model('townhouse', () => cottage(5.3, teal, 0, true));
model('inn', () => cottage(3.03, red, 0, true));
model('chalet', () => cottage(3.03, lapis, enamel, true));
model('roofline', () => cottage(4.85, lapis, 0, false));
model('stall', () => {
  for (const s of sides)
    for (const k of sides) pole([1.62 * s, -0.32, k * 0.8], [1.62 * s, 2.81, k * 0.8], 0.106, 0.082, wood);
  box(0, 2.87, -0.81, 3.94, 0.21, 0.18, brass);
  box(0, 2.29, 1.36, 3.89, 0.14, 0.2, gold);
  for (let i = 0; i < 9; i++) {
    const x = (i - 4) * 0.43,
      c = i % 2 === 0 ? red : cream;
    face(
      [
        [x - 0.219, 2.4, 1.4],
        [x + 0.219, 2.4, 1.4],
        [x + 0.219, 2.99, -0.91],
        [x - 0.219, 2.99, -0.91],
      ],
      c,
    );
    face(
      [
        [x - 0.219, 2.4, 1.4],
        [x - 0.219, 2.05, 1.45],
        [x, 1.9, 1.49],
        [x + 0.219, 2.05, 1.45],
        [x + 0.219, 2.4, 1.4],
      ],
      c,
      silk,
      [0, 0.06, 0.1, 0.06, 0],
    );
  }
  box(0, 0.39, 0.6, 3.54, 1, 1.15, wood);
  box(0, 0.86, 0.6, 3.71, 0.13, 1.28, brass);
  for (let i = -1; i <= 1; i++) {
    box(1.13 * i, 1, 0.68, 1.03, 0.22, 0.82, trim);
    for (let j = 0; j < 8; j++) {
      const x = 1.13 * i + ((j % 3) - 1) * 0.27,
        z = 0.44 + Math.floor(j / 3) * 0.24;
      turn(
        x,
        1.08 + rnd() * 0.08,
        z,
        [
          [-0.09, 0.08],
          [0.04, 0.17, [0xe54f43, 0x92cc4c, 0xffb436][i + 1]],
          [0.15, 0, [0xff8263, 0xc2db68, 0xffd853][i + 1]],
        ],
        5,
      );
    }
  }
});
model('lantern', () => {
  turn(
    0,
    0,
    0,
    [
      [-0.38, 0.24],
      [0.34, 0.23, ink],
      [0.44, 0.26, gold],
      [0.58, 0.095, brass],
      [2.44, 0.083, wood],
      [2.62, 0.28, brass],
      [3.07, 0.23, 0xffde73],
      [3.14, 0.34, wood],
      [3.43, 0, gold],
    ],
    7,
  );
  turn(
    0,
    2.64,
    0,
    [
      [0, 0.29],
      [0.4, 0.25, 0xffbd62],
      [0.45, 0, cream],
    ],
    7,
    glow,
  );
});
model('pennant', () => {
  turn(
    0,
    0,
    0,
    [
      [-0.4, 0.22],
      [0.4, 0.22, ink],
      [0.56, 0.24, gold],
      [0.65, 0.096, brass],
      [4.72, 0.08, wood],
      [4.88, 0.15, gold],
      [5.28, 0, gold],
    ],
    7,
  );
  box(0.62, 4.49, 0, 2, 0.1, 0.11, brass);
  gem(1.62, 4.47, 0, 0.12, 0.21, gold);
  flutter(0.82, 4.44, 0, 1.23, 2.97, 0xbf355a);
});
model('fence', () => {
  for (const x of sides)
    turn(
      1.48 * x,
      0,
      0,
      [
        [-0.57, 0.14],
        [1.14, 0.128, wood],
        [1.2, 0.145, brass],
        [1.43, 0, wood],
      ],
      5,
    );
  for (const y of [0.42, 0.91]) box(0, y, 0, 3.28, 0.15, 0.15, brass);
});
model('furrow', () => {
  for (let i = -2; i <= 2; i++) mass(i * 0.7, 0, 0, 0.4, 0.19, 1.72, 0x995332, 0, 0, 7, 0.06);
});
model('skiff', () => {
  turn(
    0,
    0,
    0,
    [
      [-0.27, 0.53],
      [0.44, 0.86, wood],
      [0.52, 0.88, gold],
      [0.53, 0, trim],
    ],
    10,
    0,
    2.69,
  );
  pole([0, 0.4, 0], [0, 3.68, 0], 0.08, 0.04, wood);
  for (const s of sides) {
    face(
      [
        [0, 1, 0.05],
        [1.4 * s, 1.13, 0.42],
        [0, 3.53, 0.05],
      ],
      s > 0 ? cream : red,
      silk,
      [0, 0.18, 0],
    );
    box(0, 0.62, s * 0.89, 1.41, 0.13, 0.4, brass);
  }
});
