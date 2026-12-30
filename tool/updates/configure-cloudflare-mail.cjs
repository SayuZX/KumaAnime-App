#!/usr/bin/env node
'use strict';

const {execFileSync} = require('node:child_process');
const {existsSync, readFileSync, writeFileSync} = require('node:fs');
const {cloudflareSender} = require('../../server/cloudflare-mail.cjs');
const {mailbox} = require('../../server/registration-mail.cjs');

function ask(label) {
  return execFileSync('/usr/bin/systemd-ask-password', [
    '--echo=no', '--timeout=300', '--emoji=no', '-n', label,
  ], {encoding: 'utf8', stdio: ['inherit', 'pipe', 'inherit']}).trim();
}

async function main([mode, file]) {
  let config;
  if (mode === 'init' && file && process.stdin.isTTY && !existsSync(file)) {
    console.log('Nova — Cloudflare Free. Semua input disembunyikan. Pemeriksaan hanya membaca pengaturan, tanpa mengirim email.');
    config = {
      accountId: ask('Account ID Cloudflare (32 karakter):'),
      zoneId: ask('Zone ID axiomcreative.xyz (32 karakter):'),
      recipient: ask('Satu alamat tujuan yang sudah diverifikasi di Cloudflare:'),
      token: ask('API token khusus Email Sending Write:'),
    };
  } else if (mode === 'check' && file) {
    config = JSON.parse(readFileSync(file, 'utf8'));
  } else {
    console.error('Gunakan init <file baru> dari Terminal atau check <file yang ada>.');
    process.exitCode = 1;
    return;
  }
  const sender = cloudflareSender(config, mailbox);
  const status = await sender.inspect();
  if (status !== 'ready') {
    console.error(`Cloudflare: ${status}. Periksa pengaturan mail.nova.axiomcreative.xyz. Tidak ada email yang dikirim.`);
    process.exitCode = 1;
    return;
  }
  if (mode === 'init') writeFileSync(file, JSON.stringify(config), {flag: 'wx', mode: 0o600});
  console.log('Cloudflare: verified_only. Domain aktif, pratinjau nonaktif. Tidak ada email yang dikirim.');
}

if (require.main === module) main(process.argv.slice(2)).catch(error => {
  if (Number.isInteger(error.status)) console.error(`Cloudflare HTTP ${error.status}`);
  console.error(error.message === 'invalid_cloudflare_configuration' ? 'Periksa format ID, alamat tujuan, dan token.' :
    'Tidak bisa memverifikasi Cloudflare. Periksa koneksi, ID akun dan zona, serta izin token Email Sending Write.');
  process.exitCode = 1;
});
