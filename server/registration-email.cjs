'use strict';

const validityMinutes = 5;
const origin = 'https://nova.axiomcreative.xyz';
const logo = `${origin}/img/icon-96.png`;
const contact = 'pixelraihan77@gmail.com';
const copy = {
  id: {
    subject: 'Kode verifikasi Nova', greeting: 'Halo',
    intro: 'Berikut adalah kode OTP untuk verifikasi akun Nova Anda.',
    expiry: `Kode ini hanya berlaku selama ${validityMinutes} menit dan hanya dapat digunakan sekali.`,
    warning: 'Jangan bagikan kode ini kepada siapa pun. Tim Nova tidak akan pernah meminta kode OTP Anda dalam keadaan apa pun.',
    signOff: 'Salam,', team: 'Tim Nova',
    safety: 'Waspada penipuan: Nova tidak pernah meminta kata sandi, data kartu, atau transfer dana. Jika Anda tidak meminta kode ini, abaikan email ini.',
    noReply: 'Mohon untuk tidak membalas email ini.',
    help: 'Untuk bantuan dan informasi lebih lanjut, kunjungi', contact: 'atau hubungi',
    rights: 'Hak cipta dilindungi.', from: 'dari', path: '/id/',
  },
  en: {
    subject: 'Nova verification code', greeting: 'Hello',
    intro: 'Use this one-time code to verify your Nova account.',
    expiry: `This code is valid for ${validityMinutes} minutes and can only be used once.`,
    warning: 'Do not share this code with anyone. The Nova team will never ask you for your verification code.',
    signOff: 'Regards,', team: 'The Nova team',
    safety: 'Beware of scams: Nova will never ask for your password, card details or a money transfer. If you did not request this code, ignore this email.',
    noReply: 'Please do not reply to this email.',
    help: 'For help and more information, visit our', contact: 'or contact',
    rights: 'All rights reserved.', from: 'from', path: '/',
  },
};

function registrationEmail(code, locale) {
  if (typeof code !== 'string' || !/^\d{6}$/.test(code) || !Object.hasOwn(copy, locale)) {
    throw new Error('invalid_registration_message');
  }
  const t = copy[locale];
  const faq = `${origin}${t.path}#faq`;
  const text = `${t.greeting}\n\n${t.intro}\n\n${code}\n\n${t.expiry}\n\n${t.warning}\n\n${t.signOff}\n${t.team}\n\n${t.safety}\n\n${t.noReply}\n${t.help} FAQ: ${faq} ${t.contact} ${contact}.`;
  const html = `<!doctype html>
<html lang="${locale}"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="format-detection" content="telephone=no,date=no,address=no,email=no">
<title>${t.subject}</title></head>
<body style="margin:0;padding:0;background:#f0f3f6;-webkit-text-size-adjust:100%;text-size-adjust:100%">
<div style="display:none;max-height:0;overflow:hidden;mso-hide:all">${t.expiry} ${t.warning}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#f0f3f6">
<tr><td align="center" style="padding:16px 12px 28px">
<!--[if mso]><table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0"><tr><td><![endif]-->
<table role="presentation" align="center" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:600px">
<tr><td bgcolor="#ffffff" style="border-radius:8px;background:#fff">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td style="padding:16px 20px;border-bottom:1px solid #f0f3f6">
<table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr>
<td width="24"><img src="${logo}" width="24" height="24" alt="" style="display:block;border:0;border-radius:6px"></td>
<td style="padding:0 6px;font:bold 25px/28px Arial,Helvetica,sans-serif;letter-spacing:-1px;color:#5159bf">Nova</td>
<td><span style="display:inline-block;border-radius:12px;background:#5159bf;color:#fff;font:bold 11px/16px Arial,Helvetica,sans-serif;letter-spacing:.25px;padding:0 6px">NCHAT</span></td>
</tr></table></td></tr>
<tr><td align="left" style="padding:20px 20px 36px;font:16px/24px Arial,Helvetica,sans-serif;color:#16191d">
<p style="margin:0 0 16px">${t.greeting}</p>
<p style="margin:0 0 20px">${t.intro}</p>
<table role="presentation" cellspacing="0" cellpadding="0" border="0" width="100%"><tr>
<td align="center" dir="ltr" bgcolor="#eef0ff" style="border-radius:30px;color:#464dad;background:#eef0ff;padding:12px 0;font:bold 28px/36px Arial,Helvetica,sans-serif;font-variant-numeric:tabular-nums;white-space:nowrap;user-select:all">${code}</td>
</tr></table>
<p style="margin:24px 0 16px;text-align:center;font-size:14px;line-height:20px;color:#192b49">${t.expiry}</p>
<p style="margin:0 0 16px">${t.warning}</p>
<p style="margin:0">${t.signOff}<br>${t.team}</p>
</td></tr></table></td></tr>
<tr><td align="center" style="padding:24px 20px 0;font:12px/18px Arial,Helvetica,sans-serif;color:#34383d">
<p style="margin:0 0 12px">${t.safety}</p>
<p aria-hidden="true" style="margin:0 0 12px">----------</p>
<p style="margin:0 0 12px">${t.noReply}</p>
<p style="margin:0 0 12px">${t.help} <a href="${faq}" style="color:#34383d;text-decoration:underline">FAQ</a> ${t.contact} <a href="mailto:${contact}" style="color:#34383d;text-decoration:underline;overflow-wrap:anywhere">${contact}</a>.</p>
<p style="margin:0 0 8px;font-size:10px;line-height:15px;font-weight:bold">Nova &middot; Raihan Nugroho<br>${t.rights}</p>
<p style="margin:0;font-size:11px;line-height:22px">${t.from}&nbsp; <strong style="vertical-align:middle;color:#5159bf;letter-spacing:-.7px;font-size:19px">Nova</strong></p>
</td></tr></table>
<!--[if mso]></td></tr></table><![endif]-->
</td></tr></table></body></html>`;
  return {subject: t.subject, text, html};
}

module.exports = {registrationEmail, validityMinutes};
