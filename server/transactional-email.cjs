'use strict';

const origin = 'https://nova.axiomcreative.xyz';
const resetMinutes = 15;
const copy = {
  en: {
    home: `${origin}/`, greeting: 'Hello,', team: 'The Nova team', help: 'Get help', open: 'Open Nova',
    footer: 'Nova will never ask you to send your password or verification code by email.',
    support: 'Contact Nova support',
    unexpected: 'If you did not make this change, secure your sign-in methods and review Connected Devices in Nova now.',
    ignored: 'If you did not request this, ignore this email. Do not share this link with anyone.',
    welcome: ['Welcome to Nova', 'Your account is ready. Use the same sign-in for your library, Music, NChat and the Nova community.'],
    reset: ['Reset your Nova password', 'Choose a new password for your Nova account. This will sign you out on all devices.',
      'Reset password', `This link works once and expires in ${resetMinutes} minutes.`],
    googleRecovery: ['Sign in to Nova with Google', 'This account uses Google sign-in and has no Nova password. Choose Continue with Google in Nova. If you cannot access Google, recover your Google account first.', 'Recover Google account'],
    passwordChanged: ['Your Nova password changed', 'Your password was updated. Sign in again with your new password on each of your devices.'],
    newDevice: ['New sign-in to Nova', 'A new device signed in to your Nova account. If this was not you, remove the device in Connected Devices and secure your sign-in methods.'],
    googleConnected: ['Google connected to Nova', 'A Google account was connected. You can now choose Continue with Google to sign in.'],
    googleDisconnected: ['Google disconnected from Nova', 'You can no longer sign in with the disconnected Google account. Use your remaining sign-in method.'],
    emailChanged: ['Your Nova email changed', 'The email address on your account was changed. Use the new address for email sign-in.'],
    securityAlert: ['Nova security alert', 'Please check your recent activity and Connected Devices in Nova. Remove any device you do not recognize and secure your sign-in methods.'],
  },
  id: {
    home: `${origin}/id/`, greeting: 'Halo,', team: 'Tim Nova', help: 'Dapatkan bantuan', open: 'Buka Nova',
    footer: 'Nova tidak pernah meminta Anda mengirimkan kata sandi atau kode verifikasi lewat email.',
    support: 'Hubungi tim Nova',
    unexpected: 'Jika bukan Anda yang melakukan perubahan ini, segera amankan metode masuk Anda dan periksa Perangkat Terhubung di Nova.',
    ignored: 'Jika Anda tidak memintanya, abaikan email ini. Jangan bagikan tautan ini kepada siapa pun.',
    welcome: ['Selamat datang di Nova', 'Akun Anda sudah siap. Gunakan satu akun untuk mengakses koleksi, Music, NChat, dan komunitas Nova.'],
    reset: ['Atur ulang kata sandi Nova', 'Pilih kata sandi baru untuk akun Nova Anda. Setelah itu, Anda akan keluar dari semua perangkat.',
      'Atur ulang kata sandi', `Tautan ini hanya berlaku sekali selama ${resetMinutes} menit.`],
    googleRecovery: ['Masuk ke Nova dengan Google', 'Akun ini menggunakan Google dan tidak memiliki kata sandi Nova. Pilih Lanjutkan dengan Google di Nova. Jika tidak bisa mengakses Google, pulihkan akun Google Anda terlebih dahulu.', 'Pulihkan akun Google'],
    passwordChanged: ['Kata sandi Nova Anda berubah', 'Kata sandi Anda telah diperbarui. Masuk kembali dengan kata sandi baru di setiap perangkat Anda.'],
    newDevice: ['Perangkat baru masuk ke Nova', 'Perangkat baru masuk ke akun Nova Anda. Jika bukan Anda, hapus perangkat itu di Perangkat Terhubung dan amankan metode masuk Anda.'],
    googleConnected: ['Akun Google terhubung ke Nova', 'Akun Google telah terhubung. Kini Anda dapat memilih Lanjutkan dengan Google untuk masuk.'],
    googleDisconnected: ['Akun Google terputus dari Nova', 'Anda tidak dapat lagi masuk dengan akun Google yang telah diputus. Gunakan metode masuk lain yang masih terhubung.'],
    emailChanged: ['Alamat email Nova Anda berubah', 'Alamat email akun Anda telah diubah. Gunakan alamat baru untuk masuk dengan email.'],
    securityAlert: ['Peringatan keamanan Nova', 'Periksa aktivitas terbaru dan Perangkat Terhubung di Nova. Hapus perangkat yang tidak dikenali dan amankan metode masuk Anda.'],
  },
};

function actionLink(path, token) {
  if (typeof token !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(token)) throw new Error('invalid_mail_token');
  return `${origin}/${path}#token=${token}`;
}

// All copy and URLs come from the localized templates, never account or request fields.
function renderEmail(locale, {subject, intro, code, url, action, expiry, warning}) {
  const t = copy[locale];
  const faq = `${t.home}#faq`;
  const support = `${t.home}support/`;
  const destination = url && new URL(url).hostname;
  const text = [subject, t.greeting, intro, code, expiry, url && `${action}: ${url}`, warning, t.team, t.footer,
    url !== faq && `FAQ: ${faq}`, `${t.support}: ${support}`].filter(Boolean).join('\n\n');
  const html = `<!doctype html>
<html lang="${locale}"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="format-detection" content="telephone=no,date=no,address=no,email=no">
<meta name="color-scheme" content="light dark"><meta name="supported-color-schemes" content="light dark">
<title>${subject}</title><style>
:root{color-scheme:light dark;supported-color-schemes:light dark}
@media(prefers-color-scheme:dark){
  .bg{background:#16191d!important}.sheet{background:#22262d!important;color:#f0f3f6!important}
  .note,.note a{color:#d3d8df!important}.brand{color:#afb6ff!important}.otp{background:#30355e!important;color:#eef0ff!important}
}</style></head>
<body class="bg" style="margin:0;padding:0;background:#f0f3f6;-webkit-text-size-adjust:100%;text-size-adjust:100%">
<table role="presentation" class="bg" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#f0f3f6">
<tr><td align="center" style="padding:20px 12px 28px">
<!--[if mso]><table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0"><tr><td><![endif]-->
<table role="presentation" align="center" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:600px">
<tr><td class="sheet" bgcolor="#ffffff" style="padding:24px 20px 28px;border-radius:12px;background:#fff;font:16px/24px Arial,Helvetica,sans-serif;color:#16191d">
<table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr>
<td width="28"><img src="${origin}/img/icon-96.png" width="28" height="28" alt="" style="display:block;border:0;border-radius:6px"></td>
<td class="brand" style="padding:0 6px;font:bold 25px/28px Arial,Helvetica,sans-serif;letter-spacing:-1px;color:#5159bf">Nova</td>
<td><span style="display:inline-block;border-radius:12px;background:#5159bf;color:#fff;font:bold 11px/16px Arial,Helvetica,sans-serif;letter-spacing:.25px;padding:0 6px">NCHAT</span></td>
</tr></table>
<h1 style="margin:24px 0 16px;font-size:23px;line-height:30px">${subject}</h1>
<p style="margin:0 0 12px">${t.greeting}</p><p style="margin:0 0 20px">${intro}</p>
${code ? `<p class="otp" dir="ltr" style="margin:0 0 16px;text-align:center;border-radius:30px;color:#464dad;background:#eef0ff;padding:12px 0;font:bold 28px/36px Arial,Helvetica,sans-serif;font-variant-numeric:tabular-nums;white-space:nowrap;user-select:all">${code}</p>` : ''}
${expiry ? `<p class="note" style="margin:0 0 20px;text-align:center;font-size:14px;line-height:20px;color:#34383d">${expiry}</p>` : ''}
${url ? `<table role="presentation" cellspacing="0" cellpadding="0" border="0" align="center" style="margin:0 auto"><tr>
<td align="center" bgcolor="#5159bf" style="border-radius:24px;mso-padding-alt:12px 22px"><a href="${url}" style="display:inline-block;padding:12px 22px;color:#fff;font:bold 16px/22px Arial,Helvetica,sans-serif;text-decoration:none">${action}</a></td>
</tr></table>
<p class="note" style="margin:8px 0 0;text-align:center;font-size:13px;line-height:20px;color:#34383d">${destination}</p>` : ''}
${warning ? `<p style="margin:20px 0 0">${warning}</p>` : ''}
<p style="margin:20px 0 0">${t.team}</p></td></tr>
<tr><td class="note" align="center" style="padding:20px 16px 0;font:13px/19px Arial,Helvetica,sans-serif;color:#34383d">
<p style="margin:0 0 10px">${t.footer}</p>
${url !== faq ? `<a href="${faq}" style="color:#34383d;text-decoration:underline">FAQ</a> &middot;` : ''}
<a href="${support}" style="color:#34383d;text-decoration:underline">${t.support}</a>
</td></tr></table><!--[if mso]></td></tr></table><![endif]-->
</td></tr></table></body></html>`;
  return {subject, text, html};
}

function transactionalEmail(kind, locale = 'en', token) {
  const t = copy[locale];
  if (!Array.isArray(t?.[kind])) throw new Error('invalid_transactional_message');
  const [subject, intro, label, expiry] = t[kind];
  let action = label ?? t.help;
  let url = `${t.home}#faq`;
  let warning = t.unexpected;
  switch (kind) {
    case 'reset': url = actionLink('reset-password', token); warning = t.ignored; break;
    case 'googleRecovery': url = 'https://accounts.google.com/signin/recovery'; warning = t.ignored; break;
    case 'welcome': url = t.home; action = t.open; warning = null; break;
    case 'newDevice': case 'securityAlert': warning = null; break;
  }
  return renderEmail(locale, {subject, intro, url, action, expiry, warning});
}

module.exports = {transactionalEmail, resetMinutes, actionLink, renderEmail};
