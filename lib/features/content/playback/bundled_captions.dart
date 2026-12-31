import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';

// Indonesian translations timed against the silent, public-domain Commons cuts.
// Times are in milliseconds, not frame numbers (derivative frame rates vary).
typedef _Cue = (int, int, String);

const _editions = {
  'commonsdrama:33151090': (
    unit: 'film',
    duration: 1324160,
    cues: _laborersLove,
  ),
  'commonsdrama:157394252': (
    unit: 'film',
    duration: 816100,
    cues: _straightforwardBoy,
  ),
};

bool hasIndonesianCaptions(String contentId) => _editions.containsKey(contentId);

List<Subtitle>? indonesianIntertitles(
  String contentId,
  String unitId,
  Duration duration,
) {
  final edition = _editions[contentId];
  if (edition == null ||
      unitId != edition.unit ||
      (duration.inMilliseconds - edition.duration).abs() > 1000) {
    return null;
  }
  return [
    for (final (start, end, text) in edition.cues)
      Subtitle(
        start: Duration(milliseconds: start),
        end: Duration(milliseconds: end),
        dialogue: text,
      ),
  ];
}

// https://commons.wikimedia.org/?curid=33151090 · ce85fad3337f06573dfc5f35031a24fff375fd19
const _laborersLove = <_Cue>[
  (0, 5100, 'Cheng, mantan tukang kayu, jatuh cinta\npada putri seorang dokter.'),
  (5100, 10900, 'Agar bisa menikahinya, Cheng harus\nmembuat praktik sang dokter ramai.'),
  (11500, 14300, 'Cheng, si penjual buah.'),
  (60900, 64400, 'Kedai teh tempat para berandalan berkumpul.'),
  (138400, 141400, 'Dokter miskin dan putrinya.'),
  (153400, 160300, 'Penyakitku adalah menagih uang sewamu.\nSudah tiga bulan kau menunggak!'),
  (161900, 165400, 'Usaha sedang sepi. Beri aku beberapa hari.'),
  (167800, 169900, 'Bayar dalam lima hari atau pergi!'),
  (237900, 240400, 'Tuan sakit gigi, ya?'),
  (241300, 244000, 'Tidak! Aku mencari orang\nyang melempar melon itu.'),
  (245800, 248000, 'Sial benar nasibku!'),
  (257300, 260900, 'Akhirnya ada pasien! Apa keluhan Tuan?'),
  (262300, 264900, 'Benjolan ini harus segera dioperasi!'),
  (269900, 274900, 'Bukan benjolan! Ini guci zaman Qianlong.\nSaya jual murah, mau beli?'),
  (279900, 283900, 'Aku juga menjual wadah kuas\nantik zaman Kangxi. Belilah!'),
  (302900, 305900, 'Sial benar! Mana kitab ramalanku?'),
  (356900, 359400, 'Mana kacamataku?'),
  (456900, 458900, 'Maukah kau menikah denganku?'),
  (461900, 464400, 'Tanyakan saja kepada ayahku.'),
  (467900, 470900, 'Kalau ayahmu setuju, kau sendiri mau?'),
  (482900, 484900, 'Mana tekoku?'),
  (487900, 490300, 'Kenapa tidak kau jaga baik-baik?'),
  (495300, 498300, 'Dasar berandalan! Kalian pantas dipenjara!'),
  (509800, 512400, 'Ini tekonya! Ambil kalau berani!'),
  (557300, 559500, 'Cheng menyiapkan hadiah untuk melamar.'),
  (571300, 573200, 'Aku tak mau beli buah.'),
  (575300, 580400, 'Bukan untuk dijual, Paman.\nTerimalah hadiah sederhana ini.'),
  (601300, 605400, 'Saya datang untuk melamar putri Paman.'),
  (610400, 613000, 'Kau mau menyuapku dengan buah?'),
  (615300, 619000, 'Lalu apa syaratnya, Paman?'),
  (621800, 625100, 'Kalau bisa membuat praktikku ramai,\nkau boleh menikahi putriku.'),
  (638900, 644400, 'Kecewa lamarannya ditolak, Cheng\nmenutup kios lalu pergi tidur.'),
  (785300, 787300, 'Mahyong! Tujuh kali lipat!'),
  (902300, 907400, 'Paman, kalau praktik Paman kubuat ramai,\nbenarkah putri Paman boleh kunikahi?'),
  (909800, 911600, 'Tentu saja.'),
  (917300, 919500, 'Sepakat, calon mertuaku!'),
  (961300, 965900, 'Aku harus mendatangkan pasien untuknya,\nmeski harus mematahkan leher orang!'),
  (987800, 990900, 'Jangan berkelahi lagi.\nMari makan dan minum bersama!'),
  (1009300, 1011300, 'Hati-hati, Pak! Jangan jatuh!'),
  (1105800, 1107700, 'Nikmatnya! Serasa bisa terbang!'),
  (1145300, 1148500, 'Di usia Bapak, sebaiknya kurangi minum.'),
  (1150300, 1155900, 'Anggur bagus tak akan membuatku mabuk.\nSemalam aku diberi anggur murahan.'),
  (1174800, 1178500, 'Aku jatuh gara-gara sepatu licin\nyang dibeli istriku!'),
  (1198300, 1201500, 'Hati-hati kalau melangkah, Pak.'),
  (1203800, 1209900, 'Aku tak mabuk. Pasti ada setan\nyang mendorongku dari tangga!'),
  (1270800, 1274900, 'Paman, pasienmu banyak sekali.\nBiar kubantu merawat mereka.'),
  (1305300, 1309500, 'Praktik Paman sudah ramai.\nBagaimana dengan janji Paman?'),
  (1310300, 1312300, 'Dia pantas menjadi menantuku.'),
  (1313300, 1315300, 'Ayah mertuaku!'),
];

// https://commons.wikimedia.org/?curid=157394252 · 389e4b684807430a4addb33c519f099b6c1c0e4f
const _straightforwardBoy = <_Cue>[
  (7000, 12900, 'Bocah Pemberani'),
  (13000, 16800, 'Cerita: Chūji Nozu · Skenario: Tadao Ikeda\nKamera: Isamu Nomura'),
  (17000, 21800, 'Pemeran: Tatsuo Saitō, Tomio Aoki\ndan Takeshi Sakamoto'),
  (22000, 26800, 'Sutradara: Yasujirō Ozu'),
  (27000, 31900, 'Hari ini cuacanya bagus untuk menculik anak.'),
  (55500, 58900, 'Biar Paman carikan\ntempat persembunyian yang bagus.'),
  (85900, 89400, 'Paman pandai membuat wajah lucu, ya!'),
  (100900, 103900, 'Paman, coba tirukan wajah siput!'),
  (128300, 131400, 'Ikut Paman, Nak.\nKita ke tempat yang asyik!'),
  (263400, 266400, 'Aku mau pulang! Mau pulang!'),
  (295900, 299300, 'Bagus juga anak ini.\nHebat, tumben kau berhasil!'),
  (335900, 338400, 'Nak, kau bisa apa?'),
  (341300, 343400, 'Aku bisa meniru kuda nil.'),
  (348300, 351400, 'Paman dulu yang kasih contoh!'),
  (373900, 376900, 'Coba sekali lagi!'),
  (380300, 383400, 'Anak ini bisa meniru Matsunosuke.'),
  (391300, 393000, 'Percuma merayuku!'),
  (622900, 626400, 'Cepat bawa dia pergi!\nTinggalkan saja di mana pun!'),
  (642300, 647000, 'Kalau kita mau keluar,\nPaman harus bawa banyak uang.'),
  (671300, 676400, 'Kewalahan, anak buah si penculik\nmengantar Tetsubō ke tempat semula.'),
  (706300, 709900, 'Coba tirukan lagi wajah siput!'),
  (717300, 719900, 'Paman ini penculik, tahu!'),
  (723800, 726900, 'Bohong! Mana ada penculik seperti itu!'),
  (743800, 746900, 'Hei, Paman Penculik!'),
  (786300, 789400, 'Paman itu yang membelikannya untukku.'),
  (809500, 815600, 'Bocah Pemberani · Tamat'),
];
