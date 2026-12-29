import { regions } from './data';
export { regions, spawn } from './data';
export type Point = { x: number; z: number };
export type Block = Point & { width: number; depth: number; base: number; height: number };
export type Region = keyof typeof regions;
export const regionIds = Object.keys(regions) as Region[];
export const extent = 264;
export const distance = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.z - b.z);
export function regionAt(p: Point): Region {
  let best: Region = 'meadow',
    min = Infinity;
  for (const id of regionIds) {
    const q = regions[id];
    const d = (q.x - p.x) ** 2 + (q.z - p.z) ** 2;
    if (d < min) {
      min = d;
      best = id;
    }
  }
  return best;
}
export const locations = [
  { id: 'forge', name: 'Bengkel bintang', x: 5, z: -36 },
  { id: 'shop', name: 'Pasar rempah', x: -46, z: -12 },
  { id: 'fish', name: 'Dermaga pancing', x: -55, z: 45 },
  { id: 'farm', name: 'Kebun', x: -34, z: -56 },
  { id: 'stove', name: 'Dapur', x: -41, z: -59 },
  { id: 'house', name: 'Dekorasi pondok', x: -37, z: -62 },
  { id: 'chest', name: 'Peti kuno', x: 3, z: 65 },
  { id: 'gate', name: 'Gerbang arena', x: 40, z: 53 },
  { id: 'relic', name: 'Prasasti', x: 68, z: 16 },
] as const;
export const crystalSites: [number, number][] = [
  [-3.5, 18],
  [4.1, 15],
  [-6, 10],
  [6.4, 8],
  [-5, 4],
  [3, 0],
  [-17, 8],
  [-28, 14],
  [24, -2],
  [37, -18],
  [40, -6],
  [66, 13],
  [70, 24],
  [-46, 31],
  [-49, 39],
  [37, 45],
  [41, -51],
  [37, -58],
  [-31, -61],
  [-36, -7],
  [-12, 63],
];
export const services = [
  { id: 'guild', name: 'Balai pengelana', x: -6.5, z: -25, page: 'session' },
  { id: 'weapons', name: 'Arsenal Aurelia', x: 6.5, z: -43, page: 'weapons' },
  { id: 'kitchen', name: 'Kedai Mentari', x: 6.5, z: -21.8, page: 'cook' },
  { id: 'library', name: 'Arsip Bintang', x: -6.5, z: -43, page: 'library' },
  { id: 'cathedral', name: 'Katedral Fajar', x: -6.5, z: -37, page: 'sanctuary' },
  { id: 'palace', name: 'Istana Aurelia', x: 0, z: -44.5, page: 'rank' },
  { id: 'fountain', name: 'Mata air plaza', x: 0, z: -37, page: 'sanctuary' },
  { id: 'market', name: 'Kios karavan', x: 4, z: -39.3, page: 'shop' },
] as const;
export const villagers = [
  {
    id: 'Sora',
    role: 'Penjaga Luma',
    x: -2,
    z: 13,
    homeX: -6,
    homeZ: -29,
    text: 'Menara di utara meredup. Bawa lima serpih dari padang ini ke Aurelia.',
  },
  {
    id: 'Ren',
    role: 'Pandai besi',
    x: 3,
    z: -36,
    homeX: 6,
    homeZ: -31,
    text: 'Cahaya itu terkurung di prasasti Gua Lazuardi. Bengkelku terbuka untukmu.',
  },
  {
    id: 'Mio',
    role: 'Pedagang',
    x: -43,
    z: -12,
    homeX: -47,
    homeZ: -6,
    text: 'Kebun di pondokmu cocok untuk menanam. Tukar hasilnya di kios sebelahku.',
  },
  {
    id: 'Nami',
    role: 'Pemancing',
    x: -53,
    z: 43,
    homeX: -50,
    homeZ: 39,
    text: 'Tarik saat pelampung berkilau. Masak ikan di pondok agar tenagamu pulih.',
  },
  {
    id: 'Aruna',
    role: 'Kapten gerbang',
    x: -2.6,
    z: -20.5,
    homeX: -5.8,
    homeZ: -25,
    text: 'Batas penjagaan berakhir di luar menara. Para pemburu membawa kabar tentang kemah di timur.',
  },
  {
    id: 'Lila',
    role: 'Pustakawan',
    x: -5.8,
    z: -43,
    homeX: -5.8,
    homeZ: -32,
    text: 'Jembatan Tiris mengarah ke danau. Carilah jejak air di peta sebelum menyeberang.',
  },
  {
    id: 'Haru',
    role: 'Juru masak',
    x: 5.8,
    z: -22,
    homeX: 5.8,
    homeZ: -30,
    text: 'Bawakan ikan dari dermaga Mutiara. Labu dan kuah hangat memulihkan stamina perjalananmu.',
  },
  {
    id: 'Elian',
    role: 'Penjaga mata air',
    x: -2,
    z: -37,
    homeX: -4.8,
    homeZ: -37,
    text: 'Beristirahatlah di mata air. Katedral juga memberi berkat untuk perjalanan yang panjang.',
  },
  {
    id: 'Vega',
    role: 'Pedagang senjata',
    x: 5.8,
    z: -42,
    homeX: 5.8,
    homeZ: -32,
    text: 'Bilah yang kamu pakai menentukan jangkauan serangan. Periksa atributnya sebelum bertukar.',
  },
  {
    id: 'Tala',
    role: 'Pemandu gunung',
    x: 2.6,
    z: -20.5,
    homeX: 5.8,
    homeZ: -26,
    text: 'Dari Tambang Opal, ikuti jalur utara menuju Puncak Embun. Jangan lupa membawa ramuan.',
  },
] as const;
export const waterLevel = 0;
export type Weather = 'clear' | 'mist' | 'rain' | 'wind' | 'storm';
export type Quality = 'low' | 'medium' | 'high' | 'ultra' | 'highest';
export type Theme = 'sakura' | 'amber' | 'frost';
