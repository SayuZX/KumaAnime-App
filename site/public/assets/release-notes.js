// Published notes can be Markdown, conventional commit subjects or plain text.
// Only translate known copy. Preserve the publisher's wording for new entries.
const translations = new Map([
  ['Pendaftaran berlanjut ke profil setelah verifikasi email.', 'Registration continues to your profile after email verification.'],
  ['Profil Nova dan NChat kini berbagi avatar dan banner.', 'Nova and NChat now share your avatar and banner.'],
  ['Bagikan lokasi dengan durasi pilihanmu, gunakan kontrol panggilan Android, dan lihat perkembangan rank serta pencapaian.', 'Share your location for a set time, control calls on Android and track ranks and achievements.'],
  ['Pusat Kebijakan dan pembaruan APK kini dilengkapi navigasi dan pemulihan unduhan.', 'Policy navigation is easier, and interrupted app downloads can resume.'],
  ['Pilih patch yang sesuai atau unduh APK lengkap di Pusat Pembaruan.', 'Choose an incremental update or a full APK in Update Center.'],
  ['Periksa ukuran, penghematan data, dan progres rekonstruksi aplikasi.', 'Check the download size and follow installation progress.'],
  ['Verifikasi patch lokal dari Download Center sebelum memasang.', 'Verify local updates before installing them.'],
  ['Update Center tersedia dari Pengaturan dan Tentang Nova.', 'Open Update Center from Settings or About Nova.'],
  ['Nova World diunduh saat pertama kali dimainkan. Tekstur HD tetap opsional.', 'Nova World downloads on first play. HD textures remain optional.'],
  ['Unduhan mendukung jeda, lanjutkan, dan pemulihan setelah koneksi terputus.', 'Pause and resume downloads, even after losing your connection.'],
  ['Paket diperiksa dengan tanda tangan digital dan SHA-256 sebelum diaktifkan.', 'Nova verifies digital signatures and checksums before activating packs.'],
  ['Untuk Android ARM64. Pasang sebagai pembaruan tanpa menghapus Nova sebelumnya. Pengguna Google Play harus menggunakan distribusi Google Play.', 'Install over your existing ARM64 app. Google Play users should update through Play.'],
]);

const headings = new Map([
  ['features', 'features'], ['new features', 'features'], ['added', 'features'], ['fitur baru', 'features'],
  ['improvements', 'improvements'], ['changed', 'improvements'], ['peningkatan', 'improvements'], ['penyempurnaan', 'improvements'],
  ['bug fixes', 'fixes'], ['fixes', 'fixes'], ['fixed', 'fixes'], ['perbaikan bug', 'fixes'], ['perbaikan', 'fixes'],
]);

function classify(text) {
  if (/\b(fix(?:ed|es)?|bug|crash|resolved|corrected|memperbaiki|diperbaiki|atasi|mengatasi|kembali berfungsi|berlanjut ke profil)\b/i.test(text)) return 'fixes';
  if (/^(?:add(?:ed|s)?|new|introduc(?:e|ing|ed)|support for|you can now|baru|tambah(?:kan)?|menambahkan|fitur|bagikan|pilih|kini tersedia|update center tersedia|nova world diunduh)\b/i.test(text)) return 'features';
  return 'improvements';
}

export function groupNotes(notes, lang) {
  const groups = {features: [], improvements: [], fixes: []};
  let heading;
  for (const raw of notes.split(/\r?\n/)) {
    const line = raw.trim().replace(/^#{1,6}\s*|^[-*•]\s+/, '').replace(/\*\*|`/g, '')
      .replace(/\s+\([a-f\d]{7,40}\)$/i, '').replace(/\[([^\]]+)\]\(https?:\/\/[^)]+\)/g, '$1').trim();
    if (!line || /^(?:Nova \d+(?:\.\d+)+ · Stable|Nova — pembaruan aplikasi Android|Full Changelog:|https?:\/\/|(?:ANDROID|WINDOWS) ONLY!)/i.test(line)) continue;
    const section = headings.get(line.replace(/:$/, '').toLowerCase());
    if (section) { heading = section; continue; }
    const prefix = /^(feat|fix|perf|refactor|improve|bugfix|chore|build|docs|test|ci)(?:\([^)]+\))?!?:\s*(.+)$/i.exec(line);
    const kind = prefix?.[1].toLowerCase();
    const explicit = kind === 'feat' ? 'features' : kind === 'fix' || kind === 'bugfix' ? 'fixes' : heading;
    const entries = prefix ? [prefix[2]] : translations.has(line) ? [line] : line.split(/(?<=[.!?])\s+(?=[A-Z])/);
    for (const entry of entries) {
      const value = lang === 'en' ? translations.get(entry) ?? entry : entry;
      const group = groups[explicit ?? classify(entry)];
      if (!group.includes(value)) group.push(value);
    }
  }
  return groups;
}
