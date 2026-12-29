import {contact, home, locale, repository} from './layout.mjs';

export function pages(lang) {
  const t = locale(lang);
  const support = `<a href="${home(lang)}support/">${t('Contact support', 'Hubungi dukungan')}</a>`;
  return {
    'privacy/': {
      title: t('Privacy policy', 'Kebijakan privasi'),
      description: t('How Nova handles your information on this website and in the app.', 'Cara Nova mengelola informasi di situs dan aplikasi.'),
      sections: [
        [t('This website', 'Situs ini'), t('The website does not use advertising cookies, tracking pixels or third-party analytics. Your browser remembers the opening animation for this tab. Messages typed in the demo remain in page memory and disappear on reload.', 'Situs ini tidak menggunakan cookie iklan, piksel pelacakan, atau analitik pihak ketiga. Browser mengingat animasi pembuka selama tab ini aktif. Pesan di demo hanya disimpan di memori halaman dan hilang saat halaman dimuat ulang.')],
        [t('Requests and downloads', 'Permintaan dan unduhan'), t('Our hosting and delivery providers process connection data such as your IP address and the requested file to deliver pages and updates and protect the service. Links to GitHub or an app store take you to that provider’s service.', 'Penyedia hosting dan jaringan kami memproses data koneksi seperti alamat IP dan file yang diminta untuk mengirim halaman dan pembaruan serta melindungi layanan. Tautan GitHub atau toko aplikasi akan membuka layanan penyedia tersebut.')],
        [t('On your device', 'Di perangkatmu'), t('Watch progress, music favorites, playlists and the playback queue are stored locally. Other people using this installation may see local music lists, even after you switch accounts. Manage history and downloads in the app.', 'Progres tontonan, favorit musik, playlist, dan antrean pemutaran disimpan secara lokal. Pengguna lain di instalasi yang sama dapat melihat daftar musik lokal meski kamu berganti akun. Kelola riwayat dan unduhan di aplikasi.')],
        [t('Online features', 'Fitur daring'), t('Signing in, messaging, calls, cloud saves and community features require account and service data. Profile details and messages are shared with the people and groups you select. Authentication and notifications use Firebase. Media sources such as Audius and YouTube receive the searches and playback requests needed for the source you choose.', 'Masuk, chat, panggilan, penyimpanan cloud, dan komunitas memerlukan data akun dan layanan. Detail profil dan pesan dibagikan kepada orang dan grup yang kamu pilih. Autentikasi dan notifikasi menggunakan Firebase. Sumber seperti Audius dan YouTube menerima pencarian dan permintaan pemutaran sesuai sumber pilihanmu.')],
        [t('Your choices', 'Pilihanmu'), t('Review permissions and connected devices in Settings. We do not sell or rent personal information for advertising. For questions about your account or a data request, contact Raihan Nugroho.', 'Tinjau izin dan perangkat terhubung di Pengaturan. Kami tidak menjual atau menyewakan informasi pribadi untuk iklan. Untuk pertanyaan akun atau permintaan data, hubungi Raihan Nugroho.') + ` ${support}.`],
      ],
    },
    'terms/': {
      title: t('Terms of service', 'Ketentuan layanan'),
      description: t('Terms for using Nova, its downloads and community spaces.', 'Ketentuan penggunaan Nova, unduhan, dan ruang komunitas.'),
      sections: [
        [t('Using Nova', 'Menggunakan Nova'), t('By installing or using Nova you agree to these terms and the privacy policy. If you disagree, stop using the service and remove the app. Keep your account secure, respect other members and follow each community’s rules.', 'Dengan memasang atau menggunakan Nova, kamu menyetujui ketentuan ini dan kebijakan privasi. Jika tidak setuju, berhenti menggunakan layanan dan hapus aplikasi. Jaga keamanan akun, hormati anggota lain, dan ikuti aturan komunitas.')],
        [t('Content and ownership', 'Konten dan kepemilikan'), t('Media and trademarks belong to their respective owners. Catalog listings do not grant rights to stream, copy or share a work. Use only material you have permission to access or distribute. Availability depends on the source and region.', 'Media dan merek dagang milik pemegang hak masing-masing. Entri katalog tidak memberikan hak untuk memutar, menyalin, atau membagikan karya. Gunakan hanya materi yang boleh kamu akses atau sebarkan. Ketersediaan bergantung pada sumber dan wilayah.')],
        [t('Updates and open source', 'Pembaruan dan sumber terbuka'), t('Install updates from official channels. Nova and its open-source components retain their respective licenses. These terms do not restrict rights granted by those licenses.', 'Pasang pembaruan dari kanal resmi. Nova dan komponen sumber terbukanya tunduk pada lisensi masing-masing. Ketentuan ini tidak membatasi hak yang diberikan oleh lisensi tersebut.') + ` <a href="/licenses/NOTICE.txt">${t('Credits and licenses', 'Kredit dan lisensi')}</a>.`],
        [t('Availability', 'Ketersediaan'), t('Nova is provided as is, without a guarantee of uninterrupted operation or compatibility. Back up important data. To the extent permitted by law, the developer is not liable for loss arising from installation or use.', 'Nova disediakan apa adanya, tanpa jaminan layanan bebas gangguan atau kompatibilitas. Cadangkan data penting. Sepanjang diizinkan hukum, pengembang tidak bertanggung jawab atas kerugian akibat pemasangan atau penggunaan.') + ` ${support}.`],
      ],
    },
    'support/': {
      title: t('Contact & support', 'Kontak & bantuan'),
      description: t('Get help with downloads, updates and your Nova account.', 'Dapatkan bantuan untuk unduhan, pembaruan, dan akun Nova.'),
      sections: [
        [t('Installation and updates', 'Pemasangan dan pembaruan'), t('Check the architecture and build number in Downloads. Update through the same channel you used to install Nova. For resource packs, open Settings → Update Center.', 'Periksa arsitektur dan nomor build di Unduhan. Perbarui melalui kanal yang sama dengan instalasi Nova. Untuk paket sumber daya, buka Pengaturan → Pusat Pembaruan.') + ` <a href="${home(lang)}#download">${t('Downloads', 'Unduhan')}</a>.`],
        [t('Private help', 'Bantuan pribadi'), t('Email Raihan Nugroho for account, privacy or content concerns. Include the version and device model, never passwords or verification codes.', 'Kirim email kepada Raihan Nugroho untuk masalah akun, privasi, atau konten. Sertakan versi dan model perangkat, jangan sertakan kata sandi atau kode verifikasi.') + ` <a href="${contact}">${contact.slice(7)}</a>`],
        [t('Report a bug', 'Laporkan bug'), t('Describe the steps, expected behavior and what happened. Remove personal details from screenshots before posting.', 'Jelaskan langkah, hasil yang diharapkan, dan kejadian sebenarnya. Hapus data pribadi dari tangkapan layar sebelum mengirim laporan.') + ` <a href="${repository}/issues">GitHub Issues</a>.`],
      ],
    },
  };
}

export function article({title, description, sections}) {
  return `<div class="page-head"><div class="wrap"><h1>${title}</h1><p class="lede">${description}</p></div></div>
    <article class="wrap prose">${sections.map(([heading, body]) => `<h2>${heading}</h2><p>${body}</p>`).join('\n')}</article>`;
}
