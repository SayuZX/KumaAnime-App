// SPDX-License-Identifier: GPL-3.0-only
(() => {
  'use strict';
  const verification = location.pathname === '/verify-email';
  function takeToken() {
    const fragment = location.hash;
    if (fragment || location.search) history.replaceState(null, '', location.pathname);
    return /^#token=([A-Za-z0-9_-]{43})$/.exec(fragment)?.[1];
  }
  let token = takeToken();
  const expired = verification ? 'expired' : 'forgot';
  let step = token ? (verification ? 'verify' : 'reset') : expired;
  let lang = /^id\b/i.test(navigator.language) ? 'id' : 'en';
  const t = (en, id) => lang === 'id' ? id : en;
  const actions = {
    verify: ['email/verify', 'verified'],
    reset: ['password/reset', 'updated'],
    forgot: ['password/forgot', 'sent'],
    sent: ['password/forgot', 'sent'],
  };
  const $ = selector => document.querySelector(selector);
  let busy = false;
  let failure = '';
  let until = 0;
  let clock;

  function copy() {
    return {
      verify: [t('Verify your email', 'Verifikasi emailmu'),
        t('Only confirm if you requested this email in Nova. If you didn’t, close this page. To finish signing up, return to the app on the device where you started.',
          'Konfirmasi hanya jika kamu meminta email ini di Nova. Jika tidak, tutup halaman ini. Untuk menyelesaikan pendaftaran, kembali ke aplikasi di perangkat tempat kamu mulai mendaftar.'),
        t('Verify email', 'Verifikasi email')],
      verified: [t('Email verified', 'Email terverifikasi'),
        t('Return to Nova on the device where you started signing up to finish creating your account.',
          'Kembali ke Nova di perangkat tempat kamu mulai mendaftar untuk menyelesaikan pembuatan akun.')],
      existing: [t('You already have a Nova account', 'Kamu sudah punya akun Nova'),
        t('Return to Nova and sign in. To connect Google, confirm your identity in Security.',
          'Kembali ke Nova dan masuk. Untuk menautkan Google, konfirmasi identitasmu di Keamanan.')],
      expired: [t('Verification link expired', 'Tautan verifikasi kedaluwarsa'),
        t('This link is missing, expired or already used. Open the latest email, or request a new link in Nova on the device where you started signing up.',
          'Tautan tidak lengkap, kedaluwarsa, atau sudah digunakan. Buka email terbaru atau minta tautan baru di Nova dari perangkat tempat kamu mulai mendaftar.')],
      reset: [t('Reset your password', 'Atur ulang kata sandi'),
        t('Choose a password you don’t use anywhere else. If you didn’t request a reset, close this page.',
          'Pilih kata sandi yang tidak kamu gunakan di tempat lain. Jika kamu tidak meminta pengaturan ulang, tutup halaman ini.'),
        t('Save new password', 'Simpan kata sandi baru')],
      updated: [t('Password updated', 'Kata sandi diperbarui'),
        t('Open Nova and sign in with your new password.', 'Buka Nova dan masuk dengan kata sandi barumu.')],
      forgot: [t('Request a new reset link', 'Minta tautan baru'),
        t('This link is missing, expired or already used. Enter your Nova email to request a new password reset link.',
          'Tautan tidak lengkap, kedaluwarsa, atau sudah digunakan. Masukkan email Nova untuk meminta tautan baru guna mengatur ulang kata sandi.'),
        t('Send reset link', 'Kirim tautan')],
      sent: [t('Check your email', 'Periksa emailmu'),
        t('If this address has a Nova password, we’ll send a reset link. Check your spam folder and use the most recent email.',
          'Jika alamat ini memiliki kata sandi Nova, kami akan mengirim tautan untuk mengatur ulang kata sandi. Periksa folder spam dan gunakan email terbaru.'),
        t('Resend link', 'Kirim ulang tautan')],
    }[step];
  }

  function feedback() {
    const input = $('#password').value;
    const other = $('#confirm').value;
    const valid = input.length >= 8;
    const match = valid && input === other;
    // Same four levels as Nova's PasswordPolicy; only length is mandatory.
    let score = Number(valid);
    for (const rule of [/[a-z]/, /[A-Z]/, /\d/, /[^a-zA-Z0-9]/]) if (rule.test(input)) score++;
    if (input.length >= 12 && score >= 3) score++;
    $('#rating').hidden = !input;
    $('meter').value = score;
    $('#strength').textContent = !valid || score <= 2 ? t('Weak', 'Lemah') : score === 3 ? t('Fair', 'Cukup') :
      score <= 5 ? t('Good', 'Baik') : t('Strong', 'Kuat');
    $('#match').textContent = !other ? '' : match ? t('Passwords match.', 'Kata sandi cocok.') :
      input === other ? '' : t('Passwords don’t match.', 'Kata sandi tidak cocok.');
    $('#match').classList.toggle('mismatch', Boolean(other) && input !== other);
    return !valid ? 'short' : !match ? 'mismatch' : '';
  }

  function visibility(button) {
    const input = document.getElementById(button.getAttribute('aria-controls'));
    const label = document.getElementById(`${input.id}-label`).textContent;
    button.textContent = input.type === 'password' ? t('Show', 'Lihat') : t('Hide', 'Sembunyikan');
    button.setAttribute('aria-label', `${button.textContent} ${label.toLowerCase()}`);
  }

  function submitState() {
    const button = $('button[type=submit]');
    const seconds = Math.ceil((until - Date.now()) / 1000);
    clearTimeout(clock);
    if (seconds <= 0 && failure === 'too_many_requests') {
      failure = '';
      errors();
    }
    button.disabled = busy || seconds > 0;
    button.textContent = busy ? t('Please wait…', 'Tunggu sebentar…') : seconds > 0 ?
      t(`Try again in ${seconds}s`, `Coba lagi dalam ${seconds} detik`) : copy()[2];
    if (seconds > 0) clock = setTimeout(submitState, 1000);
  }

  function errors() {
    $('#error').textContent = {
      short: t('Use at least 8 characters.', 'Gunakan minimal 8 karakter.'),
      mismatch: t('Enter the same password in both fields.', 'Masukkan kata sandi yang sama di kedua kolom.'),
      email: t('Enter a valid email address.', 'Masukkan alamat email yang valid.'),
      weak_password: t('Choose a stronger password and try again.', 'Pilih kata sandi yang lebih kuat lalu coba lagi.'),
      too_many_requests: t('Too many attempts. Wait before trying again.', 'Terlalu banyak percobaan. Tunggu sebelum mencoba lagi.'),
      delivery_unavailable: t('We couldn’t send the email. Try again later.', 'Email belum bisa dikirim. Coba lagi nanti.'),
      unavailable: t('We couldn’t complete your request. Check your connection and try again.', 'Permintaan belum berhasil. Periksa koneksi lalu coba lagi.'),
    }[failure] || '';
    $('#match').hidden = failure === 'mismatch';
    $('#password').setAttribute('aria-invalid', String(['short', 'weak_password'].includes(failure)));
    $('#confirm').setAttribute('aria-invalid', String(failure === 'mismatch'));
    $('#email').setAttribute('aria-invalid', String(failure === 'email'));
  }

  function render() {
    const [title, instructions, action] = copy();
    document.documentElement.lang = lang;
    document.title = `${title} · Nova`;
    $('#language').hidden = false;
    $('#language').lang = t('id', 'en');
    $('#language').textContent = t('Bahasa Indonesia', 'English');
    $('.brand').href = $('#home').href = t('/', '/id/');
    $('h1').textContent = title;
    $('#instructions').textContent = instructions;
    $('#home').hidden = Boolean(action);
    $('#home').textContent = t('Nova website', 'Situs Nova');
    $('form').hidden = !action;
    $('form').setAttribute('aria-busy', String(busy));
    $('#reset').hidden = step !== 'reset';
    $('#forgot').hidden = step !== 'forgot' && step !== 'sent';
    $('#google').hidden = verification || !action;
    $('#google').textContent = t('Only sign in with Google? Choose “Continue with Google” in Nova instead. You don’t need a Nova password.',
      'Hanya masuk dengan Google? Pilih “Lanjutkan dengan Google” di Nova. Kamu tidak perlu kata sandi Nova.');
    $('#email-label').textContent = t('Email address', 'Alamat email');
    $('#password-label').textContent = t('New password', 'Kata sandi baru');
    $('#confirm-label').textContent = t('Confirm password', 'Konfirmasi kata sandi');
    $('#minimum').textContent = t('At least 8 characters. Mix letters, numbers and symbols for a stronger password.',
      'Minimal 8 karakter. Gabungkan huruf, angka, dan simbol agar lebih kuat.');
    for (const input of document.querySelectorAll('input')) input.disabled = busy || input.parentElement.closest('[hidden]') !== null;
    for (const button of document.querySelectorAll('.entry button')) {
      button.disabled = busy;
      visibility(button);
    }
    if (step === 'reset') feedback();
    if (action) submitState();
    errors();
  }

  function clearPasswords() {
    for (const input of document.querySelectorAll('.entry input')) {
      input.value = '';
      input.type = 'password';
    }
  }

  async function submit(event) {
    event.preventDefault();
    if (busy || until > Date.now() || !actions[step]) return;
    const email = $('#email');
    failure = step === 'reset' ? feedback() : !email.disabled && !email.validity.valid ? 'email' : '';
    if (failure) {
      errors();
      $('input[aria-invalid=true]').focus();
      return;
    }
    const [path, next] = actions[step];
    const body = step === 'verify' ? {token} : step === 'reset' ? {token, password: $('#password').value} : {email: email.value.trim(), locale: lang};
    busy = true;
    render();
    const previous = step;
    try {
      const response = await fetch(`/api/auth/${path}`, {
        method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body),
        mode: 'same-origin', credentials: 'omit', redirect: 'error', cache: 'no-store', referrerPolicy: 'no-referrer',
        signal: AbortSignal.timeout(30000),
      });
      const {result, error} = response.headers.get('content-type')?.includes('application/json') ? await response.json() : {};
      if (response.ok && result?.[next] === true) {
        step = next;
        if (next === 'sent') until = Date.now() + 1000 * (Number(result.retryAfter) || 60);
      } else if (error?.message === 'email_already_in_use' && verification) {
        step = 'existing';
      } else if (error?.message === 'expired') {
        step = expired;
      } else if (response.status === 429 || error?.message === 'too_many_requests') {
        failure = 'too_many_requests';
        until = Date.now() + 1000 * (Number(error?.details?.retryAfter) || 60);
      } else {
        failure = ['weak_password', 'delivery_unavailable'].includes(error?.message) ? error.message : 'unavailable';
      }
    } catch {
      failure = 'unavailable';
    } finally {
      busy = false;
      if (step !== previous) {
        token = undefined;
        clearPasswords();
      }
      render();
      if (step !== previous) $('h1').focus();
      else if (failure === 'weak_password') $('#password').focus();
    }
  }

  document.addEventListener('DOMContentLoaded', () => {
    $('#language').addEventListener('click', () => {
      lang = t('id', 'en');
      render();
    });
    for (const button of document.querySelectorAll('.entry button')) button.addEventListener('click', () => {
      const input = document.getElementById(button.getAttribute('aria-controls'));
      input.type = input.type === 'password' ? 'text' : 'password';
      visibility(button);
    });
    $('form').addEventListener('input', () => {
      if (failure && !busy && Date.now() >= until) {
        failure = '';
        errors();
      }
      if (step === 'reset') feedback();
    });
    $('form').addEventListener('submit', submit);
    render();
  });
  window.addEventListener('hashchange', () => {
    if (location.hash) location.reload();
  });
  window.addEventListener('pagehide', () => {
    token = undefined;
    clearPasswords();
  });
  window.addEventListener('pageshow', event => {
    if (event.persisted) location.reload();
  });
})();
