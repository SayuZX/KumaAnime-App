#!/usr/bin/env node
'use strict';

const {generateKeyPairSync, randomBytes} = require('node:crypto');
const {readFileSync, writeFileSync} = require('node:fs');
const {senderRecords} = require('../../server/registration-mail.cjs');

function zone(records) {
  const {host, address, spf, dkimHost, dkim, dmarc} = records;
  const parts = dkim.match(/.{1,220}/g).map(part => `"${part}"`).join(' ');
  return [
    `${host}. 300 IN A ${address}`,
    `${host}. 300 IN TXT "${spf}"`,
    `${dkimHost}. 300 IN TXT ${parts}`,
    `_dmarc.${host}. 300 IN TXT "${dmarc}"`,
  ].join('\n') + '\n';
}

function main([action, path, host, address]) {
  let config;
  if (action === 'init' && path && host && address) {
    const {privateKey} = generateKeyPairSync('rsa', {
      modulusLength: 2048, privateKeyEncoding: {type: 'pkcs8', format: 'pem'},
    });
    config = {host, address, privateKey, secret: randomBytes(32).toString('hex')};
    const records = senderRecords(config);
    writeFileSync(path, JSON.stringify(config), {flag: 'wx', mode: 0o600});
    process.stdout.write(zone(records));
  } else if (action === 'dns' && path && !host) {
    config = JSON.parse(readFileSync(path, 'utf8'));
    process.stdout.write(zone(senderRecords(config)));
  } else {
    throw new Error('usage');
  }
}

if (require.main === module) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(error.code === 'EEXIST' ? 'Identity already exists. Use dns to export its public records.' :
      'Usage: configure-registration.cjs init <new-credential-file> <mail-hostname> <public-ipv4> | dns <existing-credential-file>');
    process.exitCode = 1;
  }
}
