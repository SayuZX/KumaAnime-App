'use strict';

const commonsVideo = require('./commons-video.cjs');

// Commons PD-Japan-film, 1929. A different revision or soundtrack requires review.
const editions = {
  38914840: {
    sha1: '709a02bf25f1f79ea9c7bf1e3473062d5fb3dcf4', wikidata: 'Q106399013',
    title: 'Tarō’s Train', originalTitle: '太郎さんの汽車', aliases: ['Taro’s Train', 'Tarô-san no kisha'],
    year: 1929, country: 'JP', format: 'movie', genres: ['Animation'], authors: ['Yasuji Murata'],
    en: 'A silent Japanese animated short by Yasuji Murata, released in 1929.',
    id: 'Film pendek animasi bisu Jepang karya Yasuji Murata yang dirilis pada 1929.',
  },
};

module.exports = commonsVideo({id: 'commonsanime', kind: 'anime', name: 'Wikimedia Commons · Anime', editions, healthId: '38914840'});
