'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {resumedBrowser} = require('./device-platform-coverage.cjs');

const handler = 'priority=0 preferredOrder=0 match=0x208000 specificIndex=-1 isDefault=true\n' +
  'com.android.chrome/com.google.android.apps.chrome.IntentDispatcher\n';
const first = 'topResumedActivity=ActivityRecord{181799232 u10 com.android.chrome/org.chromium.chrome.browser.firstrun.FirstRunActivity t1000030}';

test('initial browser setup is not release navigation', () => {
  for (const screen of ['FirstRunActivity', 'PrivacyConsent', 'OnboardingActivity', 'ToSActivity']) {
    const stack = first.replace('firstrun.FirstRunActivity', screen);
    assert.equal(resumedBrowser(stack, 10, handler), 'first-run');
  }
  assert.equal(resumedBrowser(first.replace('firstrun.FirstRunActivity', 'ChromeTabbedActivity'), '10', handler), 'resumed');
});

test('the handler must be resumed in the intended Android profile, not a chooser or a stale task', () => {
  assert.equal(resumedBrowser(first, '1', handler), null);
  assert.equal(resumedBrowser(first.replace('topResumedActivity', 'mLastPausedActivity'), '10', handler), null);
  assert.equal(resumedBrowser(first.replace('com.android.chrome/', 'com.android.chrome.beta/'), 10, handler), null);
  for (const name of ['app.kumaanime/.MainActivity', 'android/.ResolverActivity', 'com.android.intentresolver/.ChooserActivity', 'No activity found']) {
    const record = `topResumedActivity=ActivityRecord{100 u10 ${name} t1000030}`;
    assert.equal(resumedBrowser(record, 10, name), null);
  }
});
