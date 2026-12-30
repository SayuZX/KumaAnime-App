'use strict';

const {actionLink, renderEmail} = require('./transactional-email.cjs');
const validityMinutes = 5;
const copy = {
  id: {
    subject: 'Kode verifikasi Nova',
    intro: 'Masukkan kode berikut di Nova atau gunakan tombol untuk memverifikasi alamat email Anda. Jika Anda sedang mendaftar, lanjutkan di perangkat yang sama.',
    action: 'Verifikasi email',
    expiry: `Kode dan tautan berlaku selama ${validityMinutes} menit. Gunakan salah satunya sekali saja.`,
    warning: 'Jangan bagikan kode atau tautan ini. Jika Anda tidak meminta verifikasi, abaikan email ini dan jangan tekan tombol di atas.',
  },
  en: {
    subject: 'Nova verification code',
    intro: 'Enter this code in Nova or use the button to verify your email address. If you are signing up, continue on the device where you started.',
    action: 'Verify email',
    expiry: `The code and link expire in ${validityMinutes} minutes. You can use either one, once.`,
    warning: 'Do not share this code or link. If you did not request verification, ignore this email and do not press the button above.',
  },
};

function registrationEmail(code, locale, token) {
  if (typeof code !== 'string' || !/^\d{6}$/.test(code) || !Object.hasOwn(copy, locale)) {
    throw new Error('invalid_registration_message');
  }
  return renderEmail(locale, {...copy[locale], code, url: actionLink('verify-email', token)});
}

module.exports = {registrationEmail, validityMinutes};
