// Authoring data for tools and CPU tests. The shipped engine resolves this
// module from validated packs before initializing the simulation.
export const regions = {
  meadow: { name: 'Padang Luma', x: 0, z: 16 },
  city: { name: 'Kota Aurelia', x: 0, z: -35 },
  village: { name: 'Pasar Orin', x: -43, z: -10 },
  forest: { name: 'Hutan Mirai', x: 44, z: -9 },
  mountain: { name: 'Air Terjun Awan', x: 46, z: -61 },
  beach: { name: 'Pantai Mutiara', x: -55, z: 42 },
  cave: { name: 'Gua Lazuardi', x: 68, z: 19 },
  dungeon: { name: 'Reruntuhan Senja', x: 40, z: 57 },
  secret: { name: 'Taman yang Hilang', x: 4, z: 68 },
  home: { name: 'Pondok Aira', x: -37, z: -58 },
  bamboo: { name: 'Rimba Suzu', x: -111, z: -48 },
  fields: { name: 'Taman Nara', x: -107, z: -112 },
  river: { name: 'Sungai Tiris', x: 8, z: -118 },
  lake: { name: 'Danau Amaya', x: 88, z: -129 },
  camp: { name: 'Kemah Arang', x: 125, z: 12 },
  mine: { name: 'Tambang Opal', x: 145, z: -73 },
  snow: { name: 'Puncak Embun', x: 144, z: -173 },
  volcano: { name: 'Kawah Bara', x: 197, z: 58 },
  island: { name: 'Pulau Rahasia', x: -112, z: 136 },
  ruins: { name: 'Kuil Arunika', x: 92, z: 126 },
  steppe: { name: 'Sabana Kiran', x: -168, z: -170 },
  coast: { name: 'Tanjung Awan', x: -193, z: -39 },
  grove: { name: 'Hutan Rembulan', x: 200, z: -110 },
  highlands: { name: 'Bukit Seroja', x: 23, z: -196 },
  delta: { name: 'Muara Tiris', x: 166, z: 164 },
} as const;
export const spawn = { x: 0, z: 21 };
export const roofs = [0x3977af, 0xc74463, 0x108b72, 0xe69725, 0x8155bd];
export const contacts = {
  stone: { pitch: 224, cutoff: 3350, duration: 0.074, noise: 0.17 },
  grass: { pitch: 119, cutoff: 1550, duration: 0.14, noise: 0.29 },
  sand: { pitch: 98, cutoff: 740, duration: 0.2, noise: 0.43 },
  water: { pitch: 157, cutoff: 2280, duration: 0.26, noise: 0.35 },
};
export const idle = {
  delay: 2.6, fade: 1.8, breath: 2.54, pulse: 1.37, look: 0.85,
  settle: 0.51, wind: 3.77, blink: 4.13, close: 2.14,
};
