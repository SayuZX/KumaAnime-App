import type { Game } from '../core/game';
import { native } from '../bridge/host';
import { regionIds } from '../world/atlas';
import { escape, icon, type Icon } from './design';
import { portrait } from './portrait';
import { playerHeading } from './playerHeading';

const destinations: readonly [string, string, Icon][] = [
  ['Pasar', 'page:shop', 'shop'],
  ['Atur tim', 'page:team', 'team'],
  ['Teman', 'page:friends', 'party'],
  ['Prestasi', 'category:Prestasi', 'achievements'],
  ['Koleksi', 'page:collection', 'collection'],
  ['Talenta', 'page:skills', 'skills'],
  ['Karakter', 'page:profile', 'profile'],
  ['Peralatan', 'page:gear', 'gear'],
  ['Tas', 'page:inventory', 'inventory'],
  ['Misi', 'page:quests', 'quests'],
  ['Peta', 'page:map', 'map'],
  ['Event', 'page:events', 'events'],
  ['Musim', 'page:season', 'season'],
  ['Sahabat', 'page:pets', 'pets'],
  ['Jurnal sesi', 'page:session', 'session'],
  ['Panduan', 'page:guide', 'guide'],
  ['Surat', 'page:mail', 'mail'],
  ['Penampilan', 'page:style', 'style'],
  ['Peringkat', 'page:rank', 'rank'],
  ['Pengaturan', 'page:settings', 'settings'],
];
const months = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];
const compact = (label: string, action: string, glyph: Icon, badge = false) =>
  `<button data-do="${action}" aria-label="${label}" title="${label}" class="${badge ? 'unread' : ''}">${icon(glyph)}</button>`;
const plaque = `<svg aria-hidden="true" class="profile-sky" viewBox="0 0 440 182" preserveAspectRatio="xMidYMid slice">
  <defs><linearGradient id="northern-sky" x2=".95" y2="1"><stop stop-color="#25365c"/><stop offset=".5" stop-color="#365983"/><stop offset="1" stop-color="#69b6c5"/></linearGradient>
    <linearGradient id="comet" x1=".05" y1="1" x2=".95" y2=".2"><stop stop-color="#c6eeff" stop-opacity=".6"/><stop offset="1" stop-color="#c6eeff" stop-opacity="0"/></linearGradient>
    <path id="light" d="M0 -9Q1 -1 8 0Q1 1 0 9Q-1 1 -8 0Q-1 -1 0 -9Z"/>
  </defs><rect width="440" height="182" fill="url(#northern-sky)"/>
  <g transform="translate(355 73) rotate(18)" stroke="#bfd9fa" opacity=".24" fill="none">
    <circle r="92"/><circle r="85" stroke-dasharray="1 6" stroke-width="4"/><circle r="72" stroke-width="5"/>
    <path d="M0 -107L18 -22L62 -62L25 -12L105 0L25 14L62 62L18 23L0 104L-16 22L-62 62L-22 14L-105 0L-24 -14L-62 -62L-16 -22Z" fill="#b5cbe8"/>
    <circle r="43" stroke-width="1.4"/></g>
  <path d="M-25 -25Q-17 74 105 90T420 40Q180 119 67 92T-25 -25M-13 149C95 79 242 214 445 88Q316 205 105 136Q33 125 -13 149" fill="url(#comet)"/>
  <path d="M-8 161C107 78 281 268 456 92M-11 155C97 71 316 239 466 59M-9 -5Q0 101 187 99" stroke="#e5e3c7" stroke-width="1.3" opacity=".5" fill="none"/>
  <path d="M-17 159Q42 136 121 163T406 146Q257 228 98 174T-17 184" fill="#72b7dc"/>
  <g fill="#fff0c5"><use href="#light" x="19" y="65"/><use href="#light" x="98" y="23"/><use href="#light" x="119" y="143"/><use href="#light" x="280" y="22"/><use href="#light" x="387" y="71"/></g>
  <g fill="#e4f7ff" opacity=".8"><circle cx="253" cy="114" r="2"/><circle cx="98" cy="134" r="2"/><circle cx="23" cy="148" r="2.2"/><circle cx="140" cy="14" r="1.6"/><circle cx="361" cy="22" r="2.5"/><circle cx="230" cy="44" r="1.6"/></g></svg>`;

export function sidebar(g: Game) {
  const { player, nextXp } = g.progress;
  const { identity } = g.party;
  const [month, day] = identity.birthday.split('-').map(Number);
  const mail = identity.letters.some((l) => !l.read);
  const ready = new Set(
    g.progress
      .missions()
      .filter((m) => m.ready && !m.claimed)
      .map((m) => m.category),
  );
  const badge = (page: string) =>
    page === 'page:mail'
      ? mail
      : page === 'page:quests'
        ? !!ready.size
        : page === 'page:events'
          ? ready.has('Musim') || ready.has('Login')
          : page === 'category:Prestasi' && ready.has('Prestasi');
  return `<aside class="profile-rail" aria-label="Pintasan profil">
      ${compact('Kembali ke dunia', 'resume', 'prev')}
      <div>${compact('Mode foto', 'photo', 'photo')}${compact('Event', 'page:events', 'events', badge('page:events'))}
      ${compact('Surat', 'page:mail', 'mail', mail)}${compact('Sesi', 'page:session', 'quick')}${compact('Pengaturan', 'page:settings', 'settings')}</div>
      ${compact('Simpan dan keluar', 'page:exit', 'exit')}
    </aside>
    <div class="member-scroll"><section class="profile-banner">${plaque}
      <div class="member-id"><div>${portrait(player.appearance)}</div><span>UID ${identity.uid}</span></div>
      <div class="member-card"><div class="member-name">${playerHeading(g.online.name, g.badges)}${compact('Edit profil', 'page:edit', 'edit')}</div>
        <p>${escape(identity.signature || 'Belum ada tanda tangan')}</p>
        <div class="member-stat">Level petualang <b>${player.level}</b></div>
        <div class="level-track"><i style="width:${Math.min(100, (100 * player.xp) / nextXp)}%"></i></div>
        <div class="exp-copy">EXP <b>${player.xp} / ${nextXp}</b></div>
        <div class="member-stat">Level dunia <b>${Math.ceil(player.level / 10)}</b></div>
        <div class="member-stat">Ulang tahun <b>${month ? `${day} ${months[month - 1]}` : 'Belum diatur'}</b></div>
      </div></section>
      <nav class="profile-grid" aria-label="Menu Nova World">${destinations
        .map(
          ([label, action, glyph], i) =>
            `<button data-do="${action}" class="${badge(action) ? 'unread' : ''}" style="--entry:${i}">${icon(glyph)}<span>${label}</span></button>`,
        )
        .join('')}</nav>
      <div class="member-foot">${icon('exploration')} ${player.discovered.length} / ${regionIds.length} wilayah
        ${native && !g.guest ? '<button data-do="page:logout">Keluar akun Nova</button>' : '<button data-do="sync">Simpan perjalanan</button>'}
      </div></div>`;
}

export function editProfile(g: Game) {
  const { signature, birthday } = g.party.identity;
  const [month, day] = birthday.split('-').map(Number);
  return `<form id="edit-member"><label>Tanda tangan<input name="signature" maxlength="64" value="${escape(signature)}" autocomplete="off"></label>
    <fieldset><legend>Ulang tahun</legend><label>Tanggal<input name="day" type="number" min="1" max="31" inputmode="numeric" value="${day || ''}"></label>
    <label>Bulan<select name="month"><option value="">Belum diatur</option>${months.map((label, i) => `<option value="${i + 1}"${month === i + 1 ? ' selected' : ''}>${label}</option>`).join('')}</select></label></fieldset>
    <p>Hanya tanggal dan bulan yang disimpan dalam jurnal Nova World.</p>
    <div class="options"><button class="primary" type="submit">Simpan profil</button><button type="button" class="soft" data-do="back">Batal</button></div></form>`;
}

export function team(g: Game) {
  const p = g.progress.player;
  return `<div class="list team-list">${g.party.members
    .map(({ name, role, bonus, appearance }, index) => {
      const active = g.party.index === index;
      return `<article class="entry ${active ? 'selected' : ''}">${portrait(appearance)}<div class="copy"><small>${role}</small><h3>${name}</h3><p>${bonus}</p></div>
    <button class="${active ? 'soft' : 'primary'}" data-do="${active ? 'page:style' : `character:${index}`}">${active ? 'Penampilan' : 'Pilih'}</button></article>`;
    })
    .join('')}</div>
    <p>HP dan stamina digunakan bersama. Pilih pengelana dengan 1–3 untuk mengatur perlengkapannya.</p>
    <div class="attributes"><span>Serangan ${g.progress.stats.attack}</span><span>Pertahanan ${g.progress.stats.defense}</span></div>
    <div class="options"><button class="soft" data-do="page:gear">${icon('gear')}${escape(p.gear.find((gear) => gear.id === p.weapon)?.name ?? 'Tanpa senjata')}</button>
    ${p.gear.filter((v) => v.slot === 'weapon').length > 1 ? '<button class="primary" data-do="weapon">Ganti senjata · X</button>' : ''}</div>`;
}

export function mail(g: Game) {
  const list = g.party.identity.letters;
  return `<div class="options"><button class="soft" data-do="read-all" ${list.every((l) => l.read) ? 'disabled' : ''}>Tandai semua dibaca</button></div>
    <div class="list">${list.map(({ title, detail, read }, i) => `<article class="entry ${read ? '' : 'selected'}"><div class="item-icon">${icon(read ? 'ok' : 'mail')}</div><div class="copy"><h3>${escape(title)}</h3><p>${escape(detail)}</p></div>${read ? '' : `<button data-do="read:${i}" class="soft">Baca</button>`}</article>`).join('') || '<p>Belum ada surat.</p>'}</div>`;
}

export function friends(g: Game) {
  const saved = g.party.identity.friends;
  const peers = g.online.peers;
  const ids = new Set([...saved, ...peers.map((p) => p.id)]);
  return `<p>Teman tersimpan di jurnalmu. Status terlihat saat berada dalam ruang guild yang sama.</p>
    <div class="list">${
      [...ids]
        .map((id) => {
          const here = peers.find((peer) => peer.id === id);
          const label = here?.name ?? `Luma ${id.slice(0, 6).toUpperCase()}`;
          return `<article class="entry"><div class="copy"><h3>${escape(label)}</h3><p>${here ? 'Dalam ruang' : 'Di luar ruang'}</p></div>
        <button class="soft" data-do="friend:${escape(id)}">${saved.includes(id) ? 'Hapus' : 'Tambahkan'}</button></article>`;
        })
        .join('') || '<p>Belum ada teman di sini.</p>'
    }</div>
    ${native && !g.guest ? '<div class="options"><button data-do="page:party" class="primary">Ruang guild</button></div>' : '<p>Gunakan akun Nova di aplikasi untuk bergabung dengan teman.</p>'}`;
}
