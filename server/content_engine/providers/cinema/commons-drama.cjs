'use strict';

const commonsVideo = require('./commons-video.cjs');

// File-page IDs and revision hashes, not title matches. Commons' PD-China-film,
// PD-old-auto-expired and PD-US-expired/PD-Japan-film grants cover these silent cuts.
const editions = {
  68630790: {
    sha1: 'a0393fdbac0fab991884a9d2e96c9753e0f71cd0', wikidata: 'Q16642308', captions: true,
    title: 'Red Heroine', originalTitle: '紅俠', aliases: ['红侠', 'Hong Xia', 'Red Knight Errant'],
    year: 1929, country: 'CN', format: 'serial', episode: 6, collections: ['asian-drama'],
    genres: ['Drama', 'Action', 'Martial Arts'], authors: ['Wen Yimin'], directors: ['Wen Yimin'],
    crew: ['Wen Yimin', 'Yao Shizhong'], studios: ['Youlian Film Company'], cast: ['Fan Xuepeng', 'Xu Guohui', 'Wang Chuqin'],
    en: 'After soldiers destroy her home, a young woman learns martial arts from a hermit. This is the surviving sixth instalment of the serial.',
    id: 'Setelah tentara menghancurkan rumahnya, seorang gadis belajar bela diri dari seorang pertapa. Salinan yang masih ada ini merupakan bagian keenam dari serial tersebut.',
  },
  33151090: {
    sha1: 'ce85fad3337f06573dfc5f35031a24fff375fd19', wikidata: 'Q6467330', captions: true,
     bundledCaptions: ['id'],
    title: "Laborer's Love", originalTitle: '勞工之愛情', aliases: ['劳工之爱情', 'Romance of a Fruit Peddler'],
    year: 1922, country: 'CN', format: 'short', collections: ['asian-drama', 'short-drama'],
    genres: ['Comedy', 'Romance'], authors: ['Zhang Shichuan', 'Zheng Zhengqiu'], directors: ['Zhang Shichuan'],
    crew: ['Zhang Shichuan', 'Zheng Zhengqiu', 'Zhang Weitao'], studios: ['Mingxing Film Company'], cast: ['Zheng Zhegu', 'Zheng Zhengqiu', 'Yu Ying'],
    en: 'A fruit seller wants to marry a doctor’s daughter. To win her father over, he must bring more patients to the clinic.',
    id: 'Seorang penjual buah ingin menikahi putri dokter. Agar mendapat restu, ia harus mendatangkan lebih banyak pasien ke klinik sang ayah.',
  },
  157394252: {
    sha1: '389e4b684807430a4addb33c519f099b6c1c0e4f', wikidata: 'Q3633631', captions: true,
     bundledCaptions: ['id'],
    title: 'A Straightforward Boy', originalTitle: '突貫小僧', aliases: ['Tokkan Kozō'],
    year: 1929, country: 'JP', format: 'short', collections: ['asian-drama', 'short-drama'],
    genres: ['Comedy', 'Crime'], authors: ['Yasujirō Ozu', 'Tadao Ikeda'], directors: ['Yasujirō Ozu'],
    crew: ['Yasujirō Ozu', 'Tadao Ikeda'], studios: ['Shochiku'], cast: ['Tatsuo Saitō', 'Tomio Aoki', 'Takeshi Sakamoto'],
    en: 'Two kidnappers discover that keeping up with their young captive is harder than catching him. An abridged silent print.',
    id: 'Dua penculik kewalahan menghadapi tingkah bocah yang mereka culik. Versi pendek film bisu ini masih tersimpan.',
  },
};

module.exports = commonsVideo({id: 'commonsdrama', kind: 'series', name: 'Wikimedia Commons · Drama', editions, healthId: '68630790'});
