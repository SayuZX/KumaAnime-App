import { native } from '../bridge/host';
import type { Game } from '../core/game';
import { itemName, rewardText } from '../core/progress';
import type { Activity, Choice, SessionType } from '../core/model';
import { controlsOptions } from '../player/controllers/options';
import { graphicsOptions } from './graphics';
import { editProfile, friends, mail, sidebar, team } from './profile';
import { newSession } from '../progression/sessions';
import { duration, escape, icon, labels, local, sessions, type Icon } from './design';
import { ingredientPin, missingIngredient } from '../navigation/ingredients';
import { garden, gardenStage } from '../progression/catalog';
import { portrait } from './portrait';
import { playerHeading } from './playerHeading';
import { regionIds, regions } from '../world/atlas';
import { thumbnail } from './inventory';
import { isItem, items } from '../inventory/items';
import { recipes } from '../inventory/recipes';
import { template, definition } from '../inventory/equipment';

export const titles = {
  ...labels,
  more: 'Nova World',
  edit: 'Edit profil',
  events: 'Ikhtisar event',
  friends: 'Teman',
  team: 'Atur tim',
  mail: 'Surat perjalanan',
  controls: 'Kontrol',
  graphics: 'Grafis',
  inn: 'Penginapan',
  sanctuary: 'Berkat Fajar',
  library: 'Arsip Bintang',
  weapons: 'Arsenal Aurelia',
  riddle: 'Prasasti Lazuardi',
  logout: 'Keluar dari akun Nova',
  profile: 'Karakter',
  quests: 'Jurnal misi',
  session: 'Sesi permainan',
  guide: 'Panduan',
  talk: 'Percakapan',
  party: 'Ruang guild',
  settings: 'Pengaturan',
  rank: 'Peringkat musim',
  map: 'Atlas Nova',
  exit: 'Simpan perjalanan',
};
export type Page = keyof typeof titles;
export const tabs: Partial<Record<Page, Page[]>> = {};
for (const group of [
  ['profile', 'team', 'style', 'skills', 'pets', 'collection'],
  ['settings', 'graphics', 'controls'],
  ['inventory', 'gear', 'craft'],
  ['season', 'rank'],
] as Page[][]) {
  for (const key of group) tabs[key] = group;
}
const actions: Partial<Record<Activity, string>> = {
  shop: 'Tukar',
  craft: 'Buat',
  cook: 'Masak',
  skills: 'Pelajari',
  forge: 'Tempa',
  collection: 'Lacak',
};
export const button = (label: string, action: string, cls = '', pic?: Icon) =>
  `<button data-do="${escape(action)}" class="${cls}">${pic ? icon(pic) : ''}${escape(label)}</button>`;
const heading = (title: string, sub: string) =>
  `<div class="intro"><h2>${escape(title)}</h2><p>${escape(sub)}</p></div>`;
const line = (left: string, right: string) =>
  `<div class="row"><span>${escape(left)}</span><strong>${escape(right)}</strong></div>`;
const meter = (count: number, goal: number) =>
  `<div class="meter"><span style="width:${Math.min(100, Math.max(0, (count / goal) * 100))}%"></span></div>`;
function choice(g: Game, activity: Activity, c: Choice, ingredient = '') {
  const recipe =
    activity === 'craft' || activity === 'cook' || activity === 'shop'
      ? recipes[activity].find((r) => r.id === c.id)
      : undefined;
  if (ingredient && !recipe?.cost.some((cost) => cost.id === ingredient)) return '';
  const project = activity === 'house' ? garden.find((p) => p.id === c.id) : undefined;
  const cost = recipe?.cost ?? (project && project.id === garden[gardenStage(g.progress.player.collection)]?.id ? project.price : undefined);
  const missing = c.disabled && !c.active && cost && missingIngredient(cost, g.progress.player);
  const pin = missing && ingredientPin(missing, g.hero, g.progress.player, g.objects.points, g.battle.enemies);
  const id = recipe?.produces.id ?? c.id;
  const gear = template(id.split('#', 1)[0]);
  const item = isItem(id)
    ? items[id]
    : gear
      ? { icon: definition(id).weapon ?? definition(id).slot, rarity: gear.rarity }
      : null;
  const art = item
    ? `<img loading="lazy" decoding="async" alt="" src="${thumbnail({ icon: item.icon, rarity: item.rarity, id })}">`
    : icon(activity);
  const label = project ? local('Bangun', 'Build') : c.id.startsWith('weapon:') ? 'Beli' : (actions[activity] ?? 'Pilih');
  const action = !c.disabled ? button(label, `choose:${c.id}`, 'soft') :
    `<div class="requirement"><small class="tag">${escape(c.disabled)}</small>${pin ? button(local('Lacak', 'Track'), `ingredient:${missing}`, 'soft', 'location') : ''}</div>`;
  return `<article class="entry ${c.rarity ?? ''} ${c.active ? 'selected' : ''}">
    <div class="item-icon">${art}</div><div class="copy">${c.rarity ? `<small>${c.rarity}</small>` : ''}
    <h3>${escape(c.name)}</h3><p>${escape(c.detail)}</p>${c.cost ? `<strong class="price">${escape(c.cost)}</strong>` : ''}</div>
    ${action}</article>`;
}
export function activities(g: Game, activity: Activity, ingredient = '') {
  const p = g.progress.player;
  const choices = g.progress.options(activity);
  let intro = '';
  if (ingredient)
    intro = `<div class="recipe-filter"><strong>${escape(itemName(ingredient))}</strong>${button(local('Semua resep', 'All recipes'), 'all-recipes', 'soft', 'close')}</div>`;
  if (activity === 'house')
    intro = `<div class="recipe-filter"><strong>Pondok Aira</strong>${button(local('Tandai pondok', 'Mark cottage'), 'cottage', 'soft', 'location')}</div>`;
  if (activity === 'skills')
    intro = heading(
      `${p.skillPoints} poin talenta`,
      'Tingkatkan level untuk membuka cabang serangan dan pertahanan.',
    );
  if (activity === 'style')
    intro = `<div class="swatch">${portrait(p.appearance)}<div><h2>${escape(g.online.name)}</h2><p>Warna rambut, kulit, jubah, dan efek musim</p></div></div>`;
  if (activity === 'shop')
    intro = `<div class="options">${button('Arsenal Aurelia', 'page:weapons', 'soft', 'gear')}${button('Tas', 'page:inventory', 'soft', 'inventory')}</div>`;
  const trade = activity === 'shop' || activity === 'cook' || activity === 'forge' || activity === 'craft';
  return (
    intro +
    `<div class="list ${trade ? 'trade-list' : ''}">${
      choices
        .filter((c) => activity !== 'shop' || !c.id.startsWith('weapon:'))
        .map((item) => choice(g, activity, item, ingredient))
        .join('') || '<p>Belum ada benda. Cari serpih berkilau di padang.</p>'
    }</div>`
  );
}
export function countdown(g: Game) {
  const left = Math.max(0, Math.floor((g.clock.calendar.end - g.clock.now()) / 1000));
  return `${Math.floor(left / 86400)} hari ${Math.floor((left % 86400) / 3600)} jam ${duration(left % 3600)}`;
}
export function profile(g: Game) {
  const p = g.progress.player,
    stats = g.progress.stats;
  return `<div class="bio"><div class="portrait-wrap">${portrait(p.appearance)}</div><div><small class="kicker">Pengelana · Lv. ${p.level}</small>${playerHeading(g.online.name, g.badges)}<p>${p.xp} / ${g.progress.nextXp} EXP</p>${meter(p.xp, g.progress.nextXp)}</div></div>
    <div class="attributes">${line('HP', `${Math.ceil(g.hero.vital.hp)} / ${stats.maxHp}`)}${line('Stamina', `${Math.ceil(g.hero.vital.stamina)} / ${stats.maxStamina}`)}
    ${line('Serangan', String(stats.attack))}${line('Pertahanan', String(stats.defense))}${line('Kritis', `${Math.round(stats.crit * 100)}%`)}${line('Daya surya', `${g.hero.vital.energy}%`)}</div>
    ${line('Pengelana', g.party.active.name)}${line('Wilayah ditemukan', `${p.discovered.length} / ${regionIds.length}`)}${meter(p.discovered.length, regionIds.length)}
    <div class="options">${button('Profil utama', 'page:more', 'primary', 'profile')}${button('Peralatan', 'page:gear', 'soft', 'gear')}${button('Sapa', 'emote', 'soft', 'emote')}${button('Sesi baru', 'page:session', 'soft', 'session')}</div>`;
}
function guild(g: Game) {
  if (!native || g.guest) return '';
  const clan = g.online.clan;
  const detail = !g.online.connected
    ? local('Luring. Hubungkan kembali untuk melihat progres klan.', 'Offline. Reconnect to see clan progress.')
    : clan
      ? `Lv. ${clan.level} · ${clan.xp} XP · ${clan.reputation} reputasi · Balai ${clan.stage}/5 · ${clan.materials} bahan`
      : 'Daftarkan klan, temukan teman atau terima undangan.';
  return `<article class="entry"><div class="item-icon">${icon('party')}</div>
    <div class="copy"><h3>${clan ? escape(`[${clan.tag}] ${clan.name}`) : 'Guild Aurelia'}</h3><p>${detail}</p></div>
    ${button(clan ? 'Kelola klan' : 'Buka Guild', 'clan', 'soft')}</article>`;
}

export function session(g: Game, minutes: number) {
  const { session: s, summary } = g.progress.player;
  if (s)
    return (
      guild(g) +
      heading(sessions[s.type], s.objective) +
      meter(s.progress, s.goal) +
      line('Progres', `${s.progress} / ${s.goal}`) +
      line('Tersisa', duration(s.duration - s.elapsed)) +
      `<div class="options">${button('Lanjutkan', 'resume', 'primary')}${button('Akhiri sesi', 'end', 'soft')}</div>`
    );
  const results = summary
    ? `<article class="season-banner"><small class="kicker">${summary.success ? 'Berhasil' : 'Berakhir'} · ${duration(summary.elapsed)}</small><h2>${sessions[summary.type]}</h2>
    ${summary.rewards.length ? `<p>Bonus: ${escape(rewardText(summary.rewards))}</p>` : ''}
    ${Object.entries(summary.earned)
      .map(([id, n]) => line(itemName(id), `+${n}`))
      .join('')}</article>`
    : '';
  const list = (Object.keys(sessions) as SessionType[])
    .map((key) => {
      const s = newSession(key, minutes);
      return `<article class="entry"><div class="item-icon">${icon(key)}</div><div class="copy"><h3>${sessions[key]} · ${s.duration / 60} menit</h3><p>${escape(s.objective)}${key === 'quick' ? ` Target: ${s.goal}.` : ''}</p>
    ${key === 'quick' ? `<div class="options">${[5, 10, 15].map((v) => button(`${v} mnt`, `minutes:${v}`, v === minutes ? 'primary' : 'soft')).join('')}</div>` : ''}</div>${button('Mulai', `start:${key}`, 'soft')}</article>`;
    })
    .join('');
  return (
    guild(g) + results + heading('Rekomendasi hari ini', g.progress.recommendation) + `<div class="list">${list}</div>`
  );
}
export function options(g: Game) {
  const s = g.settings;
  const items = [
    ['music', 'Musik'],
    ['sound', 'Efek suara'],
    ['haptics', 'Getaran'],
    ['autoPickup', 'Ambil material otomatis'],
    ['rotateMap', 'Putar peta mini mengikuti kamera'],
    ['reduced', 'Kurangi gerakan'],
  ] as const;
  return (
    heading('Preferensi permainan', 'Atur suara, aksesibilitas, dan penjelajahan.') +
    items
      .filter(([key]) => key !== 'haptics' || native)
      .map(
        ([id, name]) =>
          `<button role="switch" class="row switch" aria-checked="${s[id]}" data-do="setting:${id}"><span>${name}</span><strong>${s[id] ? 'Aktif' : 'Nonaktif'}</strong></button>`,
      )
      .join('') +
    `<div class="options">${button('Dekat', 'zoom:-1', 'soft', 'plus')}${button('Jauh', 'zoom:1', 'soft', 'minus')}${button('Pusatkan kamera', 'center', 'soft', 'exploration')}</div>` +
    heading(
      'Penyimpanan',
      native
        ? g.online.connected
          ? 'Akun Nova · Sinkronisasi aktif.'
          : g.guest
            ? 'Progres tersimpan di perangkat. Masuk ke akun Nova untuk sinkronisasi.'
            : local('Luring. Sinkronkan lagi setelah terhubung.', 'Offline. Sync again when connected.')
        : 'Simpanan browser lokal. Waktu dan papan peringkat tidak terhubung ke server Nova.',
    ) +
    `<div class="options">${button(native ? 'Simpan dan sinkronkan' : 'Simpan sekarang', 'sync', 'primary', 'refresh')}${button('Pulihkan semua pengaturan', 'reset', 'soft')}</div>`
  );
}
export function extras(g: Game, page: Page) {
  switch (page) {
    case 'more':
      return sidebar(g);
    case 'edit':
      return editProfile(g);
    case 'team':
      return team(g);
    case 'friends':
      return friends(g);
    case 'mail':
      return mail(g);
    case 'graphics':
      return (
        graphicsOptions(g) +
        `<div class="options">${button('Pulihkan grafis', 'reset:graphics', 'soft', 'refresh')}</div>`
      );
    case 'controls':
      return (
        controlsOptions(g) +
        `<div class="options">${button('Pulihkan kontrol', 'reset:controls', 'soft', 'refresh')}</div>`
      );
    case 'weapons':
      return (
        heading('Bilah dan pusaka', 'Periksa atribut dan bandingkan senjata di tas setelah membeli.') +
        `<div class="list trade-list">${g.progress
          .options('shop')
          .filter((c) => c.id.startsWith('weapon:'))
          .map((c) => choice(g, 'shop', c))
          .join(
            '',
          )}</div><div class="options">${button('Peralatan', 'page:gear', 'primary', 'gear')}${button('Pasar', 'page:shop', 'soft', 'shop')}</div>`
      );
    case 'sanctuary':
      return (
        heading('Mata air Aurelia', 'Berkat penjaga memulihkan HP dan stamina. Tidak ada biaya.') +
        `<div class="options">${button('Terima berkat', 'blessing', 'primary', 'heart')}${button('Kembali', 'resume', 'soft')}</div>`
      );
    case 'library':
      return (
        heading('Catatan penjelajah', 'Tandai wilayah untuk mencari jejak penghuni dan hasil alamnya.') +
        `<div class="archive-grid">${(
          [
            [
              'bamboo',
              'Tunas Suzu',
              'Batang bambu dan buah tumbuh di lereng barat, di antara jejak serigala.',
            ],
            ['mine', 'Nadi Opal', 'Besinya cocok untuk bilah pedang. Waspadai golem dan penjaga batu.'],
            [
              'camp',
              'Asap di timur',
              'Jangan biarkan pengintai mendekat sebelum pemanah kehilangan garis bidik.',
            ],
            [
              'snow',
              'Jalan beku',
              'Bawalah senjata berunsur api dan ramuan pemulih untuk menyeberangi punggung gunung.',
            ],
            ['volcano', 'Kawah tua', 'Carilah sisik kadal bara untuk menempa sarung tangan.'],
            [
              'ruins',
              'Kuil yang sunyi',
              'Kesatria berpatroli di antara pilar. Ambil lencana mereka untuk menempa bilah baru.',
            ],
          ] as const
        )
          .map(
            ([region, title, detail]) =>
              `<article><small>${escape(regions[region].name)}</small><h3>${title}</h3><p>${detail}</p>${button('Tandai', `route:${region}`, 'soft', 'location')}</article>`,
          )
          .join('')}</div>`
      );
    case 'inn':
      return (
        heading(
          g.objects.nearest?.name ?? 'Penginapan',
          'Pulihkan HP dan stamina. Pilih waktu untuk kembali ke dunia.',
        ) +
        `<div class="options">${button('Fajar · 06.00', 'rest:6', 'soft', 'clear')}${button('Senja · 18.00', 'rest:18', 'soft', 'clear')}${button('Malam · 22.00', 'rest:22', 'soft', 'night')}</div>`
      );
    case 'riddle':
      return (
        heading(
          'Tiga pilar di balik taman',
          'Ke arah mana jarum harus menunjuk jika matahari terbit di kiri dan tenggelam di kananmu?',
        ) +
        `<div class="options">${['Utara', 'Timur', 'Selatan', 'Barat'].map((name, i) => button(name, `compass:${i}`, 'soft', 'exploration')).join('')}</div>`
      );
    case 'logout':
      return (
        heading(
          'Simpan dan keluar dari akun?',
          'Sesi Nova di perangkat ini akan diakhiri setelah perjalanan tersimpan.',
        ) +
        `<div class="options">${button('Keluar akun Nova', 'logout', 'primary', 'exit')}${button('Batal', 'back', 'soft')}</div>`
      );
    case 'guide':
      return (
        heading(
          'Berjalan mengikuti cahaya',
          'Temui Sora di jalan utara. Buka Jurnal misi untuk mengambil hadiah atau memilih tujuan lain.',
        ) +
        [
          ['Gerak', 'Joystick / WASD · Alt untuk berjalan'],
          ['Kamera', 'Geser layar · Cubit / roda untuk zoom'],
          ['Interaksi', 'Dekati benda atau warga · E'],
          ['Kombo', 'Ketuk pedang / J berurutan. Tahan untuk serangan bermuatan.'],
          ['Serangan berat', 'Kapak / U · Serang saat melayang atau melesat untuk serangan khusus.'],
          ['Kota', 'Perisai biru menandai zona aman. Temui warga pada siang hari atau baca arsip kota.'],
          [
            'Lompat dan melayang',
            'Panah atas / Spasi · Ketuk lagi di udara untuk melayang. Daki lereng dengan bergerak ke atas.',
          ],
          ['Tim', 'Pilih potret / 1–3 · X untuk mengganti senjata'],
          ['Profil dan foto', 'P atau Esc · Pilih ikon kamera di sisi kiri. Geser untuk membidik.'],
          ['Sprint / dash', 'Sepatu / Shift · Ketuk sepatu dua kali / C untuk dash'],
          ['Hindar / tangkis', 'Panah ganda / Q · Tahan perisai / F'],
          ['Kunci', 'Bidikan / R'],
          ['Es / Surya', 'K untuk membekukan · L saat energi 100%'],
          ['Peta / misi / tas', 'M / T / B · Jurnal menampilkan hadiah siap ambil'],
          ['Bantuan guild', 'Dalam ruang yang sama, sapa atau serang di dekat teman.'],
        ]
          .map(([a, b]) => line(a, b))
          .join('')
      );
    case 'talk': {
      const v = g.objects.speaking!;
      const service: Partial<Record<typeof v.id, Page>> = {
        Ren: 'forge',
        Mio: 'shop',
        Haru: 'cook',
        Lila: 'library',
        Vega: 'weapons',
        Aruna: 'session',
      };
      const next = service[v.id];
      return (
        heading(v.id, v.role) +
        `<blockquote>“${escape(v.text)}”</blockquote><div class="options">${next ? button(titles[next], `page:${next}`, 'primary', 'merchant') : ''}${button('Jurnal misi', 'page:quests', 'primary', 'quests')}${button('Sampai jumpa', 'resume', 'soft')}</div>`
      );
    }
    case 'rank':
      return (
        heading(g.progress.seasonName, 'Poin musim · 20 teratas') +
        (g.online.connected && g.online.board.length
          ? g.online.board.map((p, i) => line(`${i + 1}. ${p.name}`, `${p.score} poin`)).join('')
          : `<p>${g.online.connected ? 'Belum ada skor. Selesaikan misi musim.' : 'Peringkat tersedia saat terhubung ke akun Nova.'}</p>`)
      );
    case 'party':
      return (
        guild(g) +
        heading(
          g.online.guild || 'Jelajah bersama',
          'Bagikan kode ruang kepada teman. Pemain di sekitar dapat saling membantu menyerang atau saling menyapa.',
        ) +
        (!g.online.connected
          ? `<div class="options">${button(local('Hubungkan lagi', 'Reconnect'), 'sync', 'primary', 'refresh')}${g.online.guild ? button('Keluar ruang', 'leave', 'soft') : ''}</div>`
          : g.online.guild
          ? (g.online.peers.length ? '' : `<p>${local('Belum ada rekan di ruang ini.', 'No other players in this room yet.')}</p>`) + g.online.peers
              .map((p) => line(p.name, `${Math.round(Math.hypot(p.x - g.hero.x, p.z - g.hero.z))} m`))
              .join('') +
            `<div class="options">${button('Sapa rekan', 'emote', 'primary', 'emote')}${button('Keluar ruang', 'leave', 'soft')}</div>`
          : `<label>Kode ruang<input id="guild" type="text" autocapitalize="characters" maxlength="24" pattern="[A-Za-z0-9_\\-]{1,24}" required></label>${button('Gabung / buat', 'join', 'primary', 'party')}`)
      );
    case 'exit':
      return (
        heading(
          native ? 'Kembali ke Nova?' : 'Simpan dan jeda?',
          'Posisi dan sesi aktif dilanjutkan saat kamu kembali.',
        ) +
        `<div class="options">${button(native ? 'Simpan & keluar' : 'Simpan & jeda', 'exit', 'primary', 'exit')}${button('Batal', 'resume', 'soft')}</div>`
      );
    default:
      return '';
  }
}
