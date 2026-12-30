'use strict';

async function registrationHealth(base, request = fetch) {
  const url = new URL(base);
  if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash) {
    throw new Error('Invalid Nova gateway configuration');
  }
  url.pathname = `${url.pathname.replace(/\/+$/, '')}/nchat/v2/registration`;
  const response = await request(url, {redirect: 'error', signal: AbortSignal.timeout(8000)});
  const state = await response.json().catch(() => null);
  if (!response.ok || state?.ready !== true || state?.protocol !== 1) {
    throw new Error('Deploy and configure the registration gateway before publishing this build');
  }
}

module.exports = {registrationHealth};
if (require.main === module) registrationHealth(process.env.NOVA_API_BASE_URL).catch(() => {
  console.error('Nova registration endpoint is not ready. Release blocked.');
  process.exitCode = 1;
});
