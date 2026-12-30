function novaMailQuota() {
  return MailApp.getRemainingDailyQuota();
}

function novaMail_(event) {
  function reply(status, id, remaining) {
    return ContentService.createTextOutput(JSON.stringify({status: status, id: id, remaining: remaining}))
      .setMimeType(ContentService.MimeType.JSON);
  }
  try {
    if (!event.postData || event.postData.contents.length > 49152) return reply('invalid');
    var body = JSON.parse(event.postData.contents);
    if (typeof body.payload !== 'string' || typeof body.mac !== 'string' || !/^[a-f0-9]{64}$/.test(body.mac)) return reply('invalid');
    var key = PropertiesService.getScriptProperties().getProperty('NOVA_MAIL_HMAC_V1');
    if (!key || !/^[a-f0-9]{64}$/.test(key)) return reply('disabled');
    var signature = Utilities.computeHmacSha256Signature(body.payload, key, Utilities.Charset.UTF_8);
    var mismatch = 0;
    for (var i = 0; i < signature.length; i++) mismatch |= (signature[i] & 255) ^ parseInt(body.mac.slice(i * 2, i * 2 + 2), 16);
    if (mismatch) return reply('invalid');
    var job = JSON.parse(body.payload);
    if (job.version !== 1 || !Number.isSafeInteger(job.time) || Math.abs(Date.now() - job.time) > 60000 ||
        typeof job.id !== 'string' || !/^[a-f0-9-]{36}$/.test(job.id)) return reply('invalid');
    if (job.action === 'quota') return reply('quota', job.id, MailApp.getRemainingDailyQuota());
    if (job.action !== 'send' || typeof job.to !== 'string' || job.to.length > 254 ||
        !/^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}@[a-zA-Z0-9.-]+\.[A-Za-z]{2,63}$/.test(job.to) ||
        typeof job.subject !== 'string' || !job.subject.includes('Nova') || /[\r\n]/.test(job.subject) || job.subject.length > 120 ||
        typeof job.text !== 'string' || !job.text || typeof job.html !== 'string' || !job.html) return reply('invalid');

    // Web app runs as its owner. Keep its short replay window independent of the other services' script lock.
    var lock = LockService.getUserLock();
    if (!lock.tryLock(3000)) return reply('busy', job.id);
    try {
      var store = PropertiesService.getUserProperties();
      var recent = JSON.parse(store.getProperty('NOVA_MAIL_RECENT_V1') || '[]').filter(function (item) {
        return item.until > Date.now();
      });
      if (recent.some(function (item) { return item.id === job.id; })) return reply('duplicate', job.id);
      var quota = MailApp.getRemainingDailyQuota();
      if (quota < 1) return reply('quota', job.id, 0);
      if (recent.length >= 90) return reply('busy', job.id);
      // Record before submitting: a timeout after Google accepts must not cause another send.
      recent.push({id: job.id, until: job.time + 60001});
      store.setProperty('NOVA_MAIL_RECENT_V1', JSON.stringify(recent));
      MailApp.sendEmail({name: 'Nova', to: job.to, subject: job.subject, body: job.text, htmlBody: job.html});
      return reply('sent', job.id, quota - 1);
    } finally {
      lock.releaseLock();
    }
  } catch (error) {
    return reply('unavailable');
  }
}
