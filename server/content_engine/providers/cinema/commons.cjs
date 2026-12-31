'use strict';

const commonsVideo = require('./commons-video.cjs');

// Only these inspected file revisions (Commons page ID + revision checksum) are cleared.
// A re-upload, especially one with a new soundtrack, needs its own review.
const editions = {
  29678708: {
    sha1: '4dd818bdf10a680e1ffac13382ab05f3c5bc3249', title: 'How Animated Cartoons Are Made', year: 1919,
    country: 'US', genres: ['Documentary', 'Animation'], authors: ['John Randolph Bray', 'Wallace Carlson'],
    studios: ['Bray Studios'], wikidata: 'Q107585555', captions: true,
    en: 'Wallace Carlson takes viewers through Bray Studios to show how a cartoon goes from a drawing to the screen.',
    id: 'Wallace Carlson mengajak penonton berkeliling Bray Studios untuk melihat proses pembuatan film kartun, dari gambar hingga layar.',
  },
  80269578: {
    sha1: 'b153f14393c84e489d2b5e893b988c851f47ce06', title: 'The Great Train Robbery', year: 1903,
    country: 'US', genres: ['Western', 'Crime', 'Action'], authors: ['Edwin Stanton Porter'],
    en: 'A gang holds up a train and flees with the loot. A posse sets off after them.',
    id: 'Sekelompok perampok membajak kereta dan melarikan diri dengan hasil rampokan. Warga pun mengejar mereka.',
  },
  182482983: {
    sha1: '7ba4199a67aeb4ae8547a8fbb3d9e2bec3e44aa7', title: 'Fantasmagorie', year: 1908,
    country: 'FR', genres: ['Animation', 'Fantasy'], authors: ['Émile Cohl'],
    en: 'A hand draws a stick figure into a world where each shape turns into something else.',
    id: 'Sebuah tangan menggambar sosok manusia di dunia yang bentuk-bentuknya terus berubah.',
  },
  156003539: {
    sha1: '87b1c4241b3e371b06d4a90a6e8ad1ade9002930', title: 'Humorous Phases of Funny Faces', year: 1906,
    country: 'US', genres: ['Animation', 'Comedy'], authors: ['J. Stuart Blackton'], wikidata: 'Q2496167',
    en: 'Chalk portraits come to life and pull faces at one another.',
    id: 'Wajah-wajah yang digambar dengan kapur menjadi hidup dan saling menggoda.',
  },
  157414801: {
    sha1: '6467109bfca37765e934b3c18dcf7cd69bff7e98', title: "L’Arrivée d’un train en gare de La Ciotat", year: 1897,
    country: 'FR', genres: ['Documentary'], authors: ['Auguste Lumière', 'Louis Lumière'], aliases: ['Arrival of a Train at La Ciotat'],
    en: 'Passengers wait on the platform as a train pulls into La Ciotat.',
    id: 'Para penumpang menunggu di peron saat kereta tiba di stasiun La Ciotat.',
  },
  63463807: {
    sha1: '5ed417fdebb6d131112be8933ae2dce5aa615d20', title: 'Les Forgerons', year: 1895,
    country: 'FR', genres: ['Documentary'], authors: ['Louis Lumière'], aliases: ['The Blacksmiths'],
    en: 'Two blacksmiths work together at a forge.', id: 'Dua pandai besi bekerja bersama di tempat penempaan.',
  },
  63540224: {
    sha1: 'c740395411809bc843ff7b6f5419598512ddf4e6', title: 'Bains en mer', year: 1897,
    manifests: {
      dash: '4f0e7525bdfc5bfb5ec18b1f276e4428fb80a15f156e66f9a1d8d108ab862d7b',
      hls: 'cd1ffaea264b51bf2e5dfd5d6b5c3cd40ef0a4f4a01aa37c3ce27cce571c253b',
      playlist: '35ee3890b5fb5281f56a2befccb8aa51d88549c51dfe4df9a62dd67e8aa0e904',
    },
    country: 'FR', genres: ['Documentary'], authors: ['Louis Lumière'], aliases: ['Sea Bathing'],
    en: 'Swimmers jump from a jetty into the sea.', id: 'Para perenang melompat dari dermaga ke laut.',
  },
  145780368: {
    sha1: '9f84f7868cd0a30f16ea0701f840c920f72ed0c3', title: 'Partie d’écarté', year: 1896,
    country: 'FR', genres: ['Comedy'], authors: ['Louis Lumière'], aliases: ['The Card Game'],
    en: 'A waiter brings drinks to a lively card game.', id: 'Seorang pelayan membawa minuman ke meja permainan kartu.',
  },
  145782555: {
    sha1: 'e0b584a0a7267d21098da3c653b7c2a3dc7ad0d0', title: 'Charcuterie mécanique', year: 1896,
    country: 'FR', genres: ['Comedy'], authors: ['Louis Lumière'],
    en: 'A butcher demonstrates an impossibly fast sausage machine.', id: 'Seorang tukang daging memamerkan mesin pembuat sosis yang luar biasa cepat.',
  },
  151018032: {
    sha1: '4ec7e8c5da8101afeed33534876fcf5d55c7f92d', title: 'The Kiss', year: 1896,
    country: 'US', genres: ['Romance'], authors: ['William Heise'], cast: ['May Irwin', 'John Rice'],
    en: 'May Irwin and John Rice recreate a stage kiss for the camera.', id: 'May Irwin dan John Rice mengulang adegan ciuman panggung di depan kamera.',
  },
};

module.exports = commonsVideo({id: 'commonsfilm', kind: 'movie', name: 'Wikimedia Commons', editions, healthId: '29678708'});
