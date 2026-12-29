import {
  regional as model,
  pi,
  tau,
  cos,
  sin,
  rnd,
  tint,
  face,
  mass,
  turn,
  pole,
  box,
  hoop,
  gem,
  leaves,
  grass,
  magic,
  silk,
} from './landform.mjs';

const bark = 0x633d40,
  heart = 0xab6950,
  gilt = 0xffb854,
  iron = 0x3c3953;
const ember = 8;

function leaf(x, y, z, a, length, width, rise, color, bend) {
  const tip = [x + length * cos(a), y + rise, z + length * sin(a)];
  const mid = (s) => [
    x + length * 0.4 * cos(a) - width * s * sin(a),
    y + rise * 0.66 + length * 0.11,
    z + length * 0.4 * sin(a) + width * s * cos(a),
  ];
  face([[x, y, z], mid(-1), tip, mid(1)], [tint(color, 0.6), color, tint(color, 1.44), color], leaves, [
    0,
    bend * 0.5,
    bend,
    bend * 0.5,
  ]);
}
function vine(x, y, z, length, hue) {
  const p = (i) => [x + 0.095 * sin(i), y - (i * length) / 7, z + 0.14 * cos(i * 0.8)];
  for (let i = 0; i < 7; i++) {
    const a = p(i),
      b = p(i + 1);
    face([a, b, [b[0] + 0.043, b[1], b[2]], [a[0] + 0.043, a[1], a[2]]], 0x38793e, leaves, 0.04);
    leaf(...b, i % 2 ? 0.4 : pi - 0.32, 0.35, 0.095, -0.29, hue, 0.06);
  }
}
model('ivy', () => {
  for (let i = 0; i < 5; i++) vine((i - 2) * 0.21, 0, 0, 1.1 + rnd() * 2.33, 0x82c758);
});
model('bamboo', () => {
  for (let i = 0; i < 4; i++) {
    const x = 0.49 * cos(i * 2.4),
      z = 0.49 * sin(i * 2.4),
      h = 6 + rnd() * 3.4;
    const hue = i % 2 ? 0x5eaa57 : 0x78c669;
    const p = (j) => [x + x * (j / 8) ** 2, (h * j) / 8, z + z * (j / 8) ** 2];
    pole([x, -0.48, z], p(8), 0.119, 0.063, hue, 5);
    for (let j = 1; j <= 8; j++) {
      const u = j / 8,
        y = h * u;
      const a = [x * (1 + u), y, z * (1 + u)];
      const radius = 0.145 - 0.056 * u;
      pole(a, [a[0], y + 0.06, a[2]], radius, radius, 0xb5d577, 5);
      if (j < 5) continue;
      for (let k = 0; k < 5; k++)
        leaf(...a, i * 2.4 + j * 4 + k * 0.68, 0.61 + rnd() * 0.83, 0.093, rnd() * 0.94 - 0.47, hue, 0.19);
    }
  }
});
for (const kind of ['willow', 'cedar', 'birch'])
  model(kind, () => {
    const birch = kind === 'birch',
      tall = kind === 'cedar';
    const stem = birch ? 0xeee1be : bark;
    const hue = birch ? 0xf6b030 : tall ? 0x208965 : 0x3db4a3;
    pole([0, -0.54, 0], [0.14, 5.73, 0], birch ? 0.29 : 0.46, 0.16, stem, 7);
    if (birch)
      for (let i = 0; i < 10; i++) {
        const a = i * 2.4,
          y = i * 0.39,
          r = 0.28 - i * 0.007;
        box(y * 0.024 + r * cos(a), y, r * sin(a), 0.19, 0.069, 0.12, bark);
      }
    for (let i = 0; i < 9; i++) {
      const a = i * 2.4,
        r = (1.89 - 0.17 * i) * (birch ? 0.71 : 1);
      const x = cos(a) * r,
        z = sin(a) * r,
        y = 3.9 + i * (tall ? 0.54 : 0.35);
      pole([0.09, y * 0.6, 0], [x, y, z], 0.19, 0.07, stem, 5);
      const c = tint(hue, 0.72 + i * 0.08 + rnd() * 0.24);
      const width = (birch ? 1.03 : 1.71) * (1 - i * 0.034);
      mass(x, y, z, width, tall ? 1.07 : 1.29, width, c, leaves, 0.09, 7, 0.29);
      if (kind === 'willow' && i < 6) {
        for (let k = 0; k < 3; k++)
          vine(x + cos(a + k * 0.62), y, z + sin(a + k * 0.62), 2.46 + rnd() * 0.71, 0x81ce82);
      }
      for (let j = 0; j < 6; j++) {
        const b = a + (j * tau) / 6;
        leaf(
          x + width * 0.77 * cos(b),
          y + 0.22,
          z + width * 0.77 * sin(b),
          b,
          0.82,
          0.21,
          rnd() - 0.5,
          hue,
          0.2,
        );
      }
    }
  });
model('fir', () => {
  pole([0, -0.57, 0], [0, 6.7, 0], 0.4, 0.12, bark);
  for (let i = 0; i < 5; i++) {
    const y = 1.1 + i * 1.27,
      r = 2.17 - 0.3 * i;
    turn(
      0,
      y,
      0,
      [
        [0, r],
        [0.41, r * 0.79, 0x1e676a, 0.06],
        [2.35, 0, 0x439e9f, 0.08],
      ],
      9,
    );
    turn(
      0,
      y + 0.42,
      0,
      [
        [0, r * 0.88],
        [0.25, r * 0.78, 0x9ab5da],
        [2.03, 0, 0xe5faff],
      ],
      9,
    );
  }
});

// Three silhouette families share the distance bands. Impostors are single
// opaque cutout fans, not alpha textures: they still occlude one another.
for (const [family, hue, h, r] of [
  ['broad', 0x55a85d, 7.3, 2.74],
  ['needle', 0x368868, 8.53, 2],
  ['cane', 0x76ad4a, 8.3, 1.4],
]) {
  model(`${family}Card`, () => {
    face(
      [
        [-0.29, -0.67, 0],
        [0.29, -0.67, 0],
        [0.17, 4.3, 0],
        [-0.17, 4.3, 0],
      ],
      bark,
    );
    const p = (x, y) => [x * r, y * h, 0];
    if (family === 'needle') {
      for (let i = 0; i < 3; i++) {
        const s = 1 - 0.21 * i;
        face(
          [p(-s, 0.22 + i * 0.2), p(s, 0.22 + i * 0.2), p(0, 0.6 + i * 0.2)],
          [tint(hue, 0.62), hue, tint(hue, 1.39)],
          leaves,
        );
      }
    } else {
      for (let i = 0; i < 3; i++) {
        const x = 0.44 * (i - 1),
          y = i === 1 ? 0.71 : 0.61;
        face(
          [
            p(x - 0.56, y - 0.08),
            p(x, y - 0.22),
            p(x + 0.56, y - 0.06),
            p(x + 0.38, y + 0.16),
            p(x, y + 0.29),
            p(x - 0.49, y + 0.15),
          ],
          [hue, tint(hue, 0.45), hue, hue, tint(hue, 1.48), hue],
          leaves,
        );
      }
    }
  });
  model(`${family}Low`, () => {
    pole([0, -0.69, 0], [0, 4.81, 0], 0.36, 0.21, bark, 4);
    if (family === 'needle') {
      for (let i = 0; i < 3; i++)
        turn(
          0,
          1.65 + 1.8 * i,
          0,
          [
            [0, r - 0.4 * i],
            [3.25, 0, hue, 0.06],
          ],
          6,
          leaves,
        );
    } else {
      for (let i = 0; i < 4; i++) {
        const x = i === 3 ? 0 : cos(i * 2.09) * 0.48 * r,
          z = i === 3 ? 0 : sin(i * 2.09) * 0.48 * r;
        mass(x, i === 3 ? h - 1.3 : h - 2.82, z, r * 0.65, 1.58, r * 0.65, hue, leaves, 0.08, 4);
      }
    }
  });
}
model('fern', () => {
  for (let i = 0; i < 8; i++) {
    const a = 2.4 * i;
    for (let j = 0; j < 5; j++) {
      const r = j * 0.14;
      for (const s of [-1, 1])
        leaf(
          cos(a) * r,
          sin(r * 2.9) * 0.42 - 0.04,
          sin(a) * r,
          a + s * 0.7,
          0.36 - r * 0.23,
          0.071,
          0.19 - r * 0.38,
          i % 2 ? 0x389954 : 0x68ba55,
          0.064,
        );
    }
  }
});
model('mushroom', () => {
  for (let i = 0; i < 3; i++) {
    const h = 0.17 + i * 0.085,
      x = cos(2.4 * i) * 0.22,
      z = sin(2.4 * i) * 0.21;
    pole([x, -0.11, z], [x, h, z], 0.061, 0.035, 0xf9eac0, 4);
    turn(
      x,
      h,
      z,
      [
        [-0.07, 0],
        [0, h * 0.62, 0xffdeae],
        [0.086, h * 0.46, 0xf75c42],
        [h * 0.51, 0, 0xfe8857],
      ],
      6,
    );
    for (let j = 0; j < 3; j++)
      gem(
        x + 0.32 * h * cos(j * 2.09),
        h + h * 0.38,
        z + 0.32 * h * sin(j * 2.09),
        0.023,
        0.026,
        0xffe1a7,
        0,
      );
  }
});
model('litter', () => {
  pole([-0.51, -0.04, 0], [0.39, 0.09, 0.14], 0.068, 0.035, bark, 4);
  pole([0, 0.035, 0.08], [0.19, 0.13, 0.33], 0.04, 0.012, heart, 4);
  for (let i = 0; i < 6; i++)
    leaf(rnd() - 0.51, 0.026, rnd() - 0.5, rnd() * tau, 0.19, 0.054, 0.041, i % 2 ? 0xc5602e : 0xe79232, 0);
});
for (const [kind, hue] of [
  ['straw', 0xebab4b],
  ['iceGrass', 0xb6d5de],
])
  model(kind, () => {
    for (let i = 0; i < 8; i++) {
      const a = i * 2.4,
        h = (0.55 + 0.43 * rnd()) * (kind === 'straw' ? 1 : 0.41);
      face(
        [
          [0.12 * cos(a), -0.11, 0.12 * sin(a)],
          [0.27 * cos(a), -0.11, 0.27 * sin(a)],
          [0.37 * cos(a), h, 0.37 * sin(a)],
        ],
        [tint(hue, 0.42), hue, tint(hue, 1.57)],
        grass,
        [0, 0, 0.16],
      );
    }
  });

model('warFlag', () => {
  pole([0, -0.5, 0], [0, 5.4, 0], 0.145, 0.085, bark);
  pole([0, 5.1, 0], [1.73, 5.1, 0], 0.06, 0.06, heart);
  for (let i = 0; i < 6; i++) {
    const p = (x, y) => [0.06 + x * 0.26, y, 0.054 * sin(x * 2.4)];
    face(
      [p(i, 5.1), p(i + 1, 5.1), p(i + 1, 2.6 + 0.2 * (i % 2)), p(i + 0.5, 2.27), p(i, 2.6)],
      i === 0 || i === 5 ? gilt : 0xae3442,
      silk,
      [0, 0, 0.064, 0.086, 0.064],
    );
  }
  gem(0.86, 4.11, 0.14, 0.45, 0.81, 0xffcb57, magic);
});
model('palisade', () => {
  for (let i = 0; i < 10; i++) {
    const x = i * 0.46 - 2.07,
      h = 2.5 + rnd() * 0.5;
    turn(
      x,
      0,
      0,
      [
        [-0.59, 0.24],
        [h, 0.22, i % 2 ? bark : heart],
        [h + 0.61, 0, 0xf3b25c],
      ],
      5,
    );
  }
  for (const y of [0.59, 1.96]) box(0, y, 0.19, 4.73, 0.24, 0.27, iron);
});
model('pavilion', () => {
  turn(
    0,
    0,
    0,
    [
      [-0.56, 2.51],
      [0.52, 2.36, 0x652e43],
      [0.73, 2.31, 0xc67647],
      [2.28, 2.19, 0xa04639],
      [2.47, 2.69, 0xf39d52],
      [4.08, 0.47, 0xb54239],
      [4.53, 0, gilt],
    ],
    8,
  );
  for (const sign of [-1, 1]) {
    pole([sign * 1.23, -0.34, 2.11], [0, 3.4, 1.6], 0.11, 0.072, bark);
    box(sign * 0.47, 1.08, 2.18, 0.93, 2.38, 0.13, 0x452c43);
  }
  hoop(0, 2.08, 2.37, 0.38, 0.08, gilt, 12);
  gem(0, 2.08, 2.39, 0.12, 0.23, 0xf35430, magic);
});
model('brazier', () => {
  turn(
    0,
    0,
    0,
    [
      [-0.49, 0.56],
      [0.25, 0.67, iron],
      [0.64, 0.42, 0x947889],
      [0.95, 0.81, iron],
      [1.08, 0.81, gilt],
      [1.05, 0, 0xce3922],
    ],
    8,
  );
  for (let i = 0; i < 8; i++) {
    const x = 0.37 * cos(i * 2.4),
      z = 0.37 * sin(i * 2.4);
    turn(
      x,
      1,
      z,
      [
        [0, 0.27],
        [0.49, 0.23, 0xff9e27, 0.05],
        [0.81 + rnd() * 0.84, 0, 0xff5724, 0.19, 0.17],
      ],
      5,
      ember,
    );
  }
});
model('oreCart', () => {
  for (let i = 0; i < 3; i++) box(0, 0.49 + i * 0.25, 0, 1.73, 0.23, 1.33, heart);
  for (const x of [-0.63, 0.63]) {
    box(x, 0.85, 0, 0.13, 0.98, 1.42, iron);
    for (const z of [-0.68, 0.68]) hoop(x, 0.24, z, 0.36, 0.19, iron, 8);
  }
  for (let i = 0; i < 7; i++)
    gem(1.18 * (rnd() - 0.5), 1.27, rnd() - 0.5, 0.24, 0.31 + 0.43 * rnd(), 0x4bb8da, magic);
});
model('fordPost', () => {
  turn(
    0,
    0,
    0,
    [
      [-4.5, 0.18],
      [0.46, 0.17, bark],
      [0.55, 0.18, gilt],
      [0.61, 0.19, bark],
      [0.61, 0, heart],
    ],
    6,
  );
  for (const s of [-1, 1]) box(0, 0.88, 0.11 * s, 0.044, 0.54, 0.043, iron);
  gem(0, 0.87, 0, 0.13, 0.26, 0xffc767);
  turn(
    0,
    1.1,
    0,
    [
      [0, 0.28],
      [0.24, 0, iron],
    ],
    6,
  );
});
model('minehead', () => {
  for (const s of [-1, 1]) {
    mass(s * 3.74, 1.25, -0.88, 2.1, 4.37, 2.1, 0x675974, 0, 0, 7);
    box(s * 2.57, 1.94, 0.39, 0.49, 5.41, 0.62, bark, 0, s * 0.14);
    box(s * 0.79, 0.068, 2.27, 0.089, 0.14, 6.83, iron);
    gem(s * 2.63, 2.63, 0.94, 0.23, 0.41, gilt);
    for (const y of [1.17, 3.89]) box(s * (2.87 - 0.14 * y), y, 0.39, 0.65, 0.22, 0.71, iron);
  }
  for (let j = 0; j < 10; j++) box(0, 0.033, j * 0.63, 2.17, 0.088, 0.24, heart);
  box(0, 2.14, -1.77, 7.53, 4.94, 0.96, 0x251d38);
  box(0, 4.51, 0.39, 7.83, 0.61, 0.82, heart);
  mass(0, 5.31, -1.12, 4.93, 1.22, 2.11, 0x6b5c72);
  for (const s of [-1, 1]) pole([s * 0.52, 4.12, 0.86], [-s * 0.52, 5.02, 0.86], 0.069, 0.069, gilt);
});
model('basalt', () => {
  for (let i = 0; i < 6; i++) {
    const x = i ? cos(i * 2.4) * 0.57 : 0,
      z = i ? sin(i * 2.4) * 0.57 : 0;
    const h = i ? 0.63 + 0.82 * rnd() : 2.37;
    turn(
      x,
      0,
      z,
      [
        [-0.93, 0.36],
        [0.38, 0.38, 0x372c47],
        [0.43, 0.38, 0xef4b19],
        [h, 0.32, 0x59415c],
        [h, 0, 0x6d5262],
      ],
      6,
    );
    gem(x + 0.23, h * 0.55, z + 0.23, 0.05, 0.34 * h, 0xff6820, ember);
  }
});
