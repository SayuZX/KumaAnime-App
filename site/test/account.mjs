import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';

export async function accountChecks(browser, base) {
  const token = randomBytes(32).toString('base64url');
  const context = await browser.newContext({locale: 'en-US', colorScheme: 'light', viewport: {width: 320, height: 680}});
  const page = await context.newPage();
  page.setDefaultTimeout(4000);
  const errors = [];
  const requests = [];
  let reply;
  page.on('pageerror', e => errors.push(e.name));
  page.on('request', request => {
    if (request.url().includes(token) || request.headers().referer?.includes(token)) errors.push('Token exposed in request URL or referrer');
  });
  await page.route('**/api/auth/**', async route => {
    const request = route.request();
    requests.push({method: request.method(), path: new URL(request.url()).pathname, body: request.postDataJSON(), referrer: request.headers().referer});
    await route.fulfill(reply ?? {status: 500, json: {}});
  });
  const open = async (path, fragment = `#token=${token}`) => {
    const url = new URL(path, base).href;
    if (page.url() === url) await page.goto('about:blank');
    const response = await page.goto(url + fragment);
    assert.equal(response.status(), 200);
    assert.equal(response.request().redirectedFrom(), null);
    assert.equal(response.headers()['referrer-policy'], 'no-referrer');
    assert.match(response.headers()['cache-control'], /no-store/);
    assert.match(response.headers()['content-security-policy'], /form-action 'none'/);
    assert.equal(page.url(), url);
  };
  const submit = page.locator('button[type=submit]');
  const heading = name => page.getByRole('heading', {name, exact: true}).waitFor();
  const fits = async () => assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
  try {
    for (const file of ['assetlinks.json', 'apple-app-site-association']) {
      const response = await context.request.get(new URL(`/.well-known/${file}`, base).href, {maxRedirects: 0});
      assert.equal(response.status(), 200);
      assert.match(response.headers()['content-type'], /^application\/json/);
      await response.json();
    }
    for (const path of ['email/verify', 'password/reset', 'password/forgot']) {
      const url = new URL(`/api/auth/${path}`, base).href;
      assert.equal((await context.request.get(url)).status(), 405);
      assert.equal((await context.request.post(url, {headers: {Origin: 'https://example.org'}, data: {}})).status(), 403);
    }
    const change = await context.request.post(new URL('/api/auth/password/change', base).href, {data: {}});
    assert.ok([404, 405].includes(change.status()));
    await open('/verify-email', '#token=invalid');
    await heading('Verification link expired');
    assert.ok(await submit.isHidden());
    await open('/verify-email', `#token=${token}&token=${token}`);
    await heading('Verification link expired');
    await open('/verify-email');
    await heading('Verify your email');
    await fits();
    assert.equal(requests.length, 0);
    reply = {status: 503, json: {error: {message: 'identity_unavailable'}}};
    await submit.click();
    await page.getByRole('alert').waitFor();
    assert.equal(requests[0].path, '/api/auth/email/verify');
    assert.equal(requests[0].method, 'POST');
    assert.equal(requests[0].referrer, undefined);
    assert.ok(requests[0].body.token === token);
    reply = {json: {result: {verified: true}}};
    await submit.click();
    await heading('Email verified');
    assert.ok(await submit.isHidden());
    await page.reload();
    await heading('Verification link expired');
    assert.equal(requests.length, 2);

    await page.emulateMedia({colorScheme: 'dark'});
    await open('/reset-password');
    const password = page.getByLabel('New password', {exact: true});
    const confirm = page.getByLabel('Confirm password', {exact: true});
    await password.fill('Short');
    await confirm.fill('Short');
    await submit.click();
    assert.equal(await password.getAttribute('aria-invalid'), 'true');
    const value = `A+${randomBytes(10).toString('hex')} `;
    await password.fill(value);
    await submit.click();
    assert.equal(await confirm.getAttribute('aria-invalid'), 'true');
    assert.equal(requests.length, 2);
    assert.ok(await page.locator('#match').isHidden());
    await confirm.fill(value);
    await page.getByRole('button', {name: 'Show confirm password'}).click();
    assert.equal(await confirm.getAttribute('type'), 'text');
    assert.equal(await password.getAttribute('type'), 'password');
    await page.getByRole('button', {name: 'Bahasa Indonesia'}).click();
    await fits();
    assert.equal(await page.locator('html').getAttribute('lang'), 'id');
    reply = {json: {result: {updated: true}}};
    await submit.click();
    await heading('Kata sandi diperbarui');
    assert.equal(requests[2].path, '/api/auth/password/reset');
    assert.ok(requests[2].body.password === value && requests[2].body.token === token);
    assert.equal(await page.locator('#password').inputValue(), '');
    assert.equal(await page.locator('#confirm').inputValue(), '');

    await open('/reset-password');
    await password.fill(value);
    await confirm.fill(value);
    reply = {status: 400, json: {error: {message: 'expired'}}};
    await submit.click();
    await heading('Request a new reset link');
    assert.ok(await page.locator('#google').isVisible());
    await page.getByLabel('Email address').fill('reader@example.org');
    reply = {json: {result: {sent: true, retryAfter: 60}}};
    await submit.click();
    await heading('Check your email');
    assert.ok(await submit.isDisabled());
    assert.equal(requests[4].path, '/api/auth/password/forgot');
    assert.deepEqual(requests[4].body, {email: 'reader@example.org', locale: 'en'});
    await open('/reset-password', '');
    await page.getByLabel('Email address').fill('reader@example.org');
    reply = {status: 429, json: {error: {message: 'too_many_requests', details: {retryAfter: 12}}}};
    await submit.click();
    await page.getByText(/Too many attempts/).waitFor();
    assert.ok(await submit.isDisabled());
    assert.match(await submit.innerText(), /Try again in 1[012]s/);
    await open('/verify-email');
    reply = {status: 409, json: {error: {message: 'email_already_in_use'}}};
    await submit.click();
    await heading('You already have a Nova account');
    assert.ok(await submit.isHidden());
    assert.deepEqual(errors, []);
  } finally {
    await context.close();
  }
}
