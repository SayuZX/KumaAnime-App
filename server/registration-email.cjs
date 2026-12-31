'use strict';

const {actionLink, renderEmail} = require('./transactional-email.cjs');
const validityMinutes = 5;
const copy = {
  id: {
    subject: 'Kode verifikasi Nova',
    intro: 'Masukkan kode ini di aplikasi Nova pada perangkat yang Anda gunakan untuk meminta verifikasi.',
    action: 'Verifikasi email',
    expiry: `Berlaku ${validityMinutes} menit. Gunakan kode atau tautan di bawah ini sekali saja.`,
    warning: 'Jangan bagikan kode atau tautan ini. Jika Anda tidak meminta verifikasi, abaikan email ini.',
  },
  en: {
    subject: 'Nova verification code',
    intro: 'To verify your email address, enter this code in Nova on the device where you requested it.',
    action: 'Verify email',
    expiry: `Valid for ${validityMinutes} minutes. Use either the code or the link below once.`,
    warning: 'Do not share this code or link. If you did not request verification, ignore this email.',
  },
};

function registrationEmail(code, locale, token) {
  if (typeof code !== 'string' || !/^\d{6}$/.test(code) || !Object.hasOwn(copy, locale)) {
    throw new Error('invalid_registration_message');
  }
  return renderEmail(locale, {...copy[locale], code, url: actionLink('verify-email', token)});
}

module.exports = {registrationEmail, validityMinutes};
