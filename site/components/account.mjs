const passwordField = (id, hint) => `<div>
        <label for="${id}" id="${id}-label"></label>
        <div class="entry">
          <input id="${id}" type="password" autocomplete="new-password" required minlength="8" aria-describedby="${hint} error" spellcheck="false" autocapitalize="none">
          <button type="button" aria-controls="${id}"></button>
        </div>
      </div>`;

export function accountPage(assets) {
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="referrer" content="no-referrer">
  <meta name="robots" content="noindex, nofollow, noarchive">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <title>Nova</title>
  <script src="${assets.get('account.js')}"></script>
  <link rel="icon" href="/img/nova.svg">
  ${['tokens', 'site', 'account'].map(name => `<link rel="stylesheet" href="${assets.get(`${name}.css`)}">`).join('\n  ')}
</head>
<body>
  <header>
    <a class="brand" href="/"><img src="/img/nova.svg" width="32" height="32" alt="">Nova</a>
    <button class="btn btn-sm" type="button" id="language" hidden></button>
  </header>
  <main>
    <noscript>Enable JavaScript and reopen the link in your email.<br><span lang="id">Aktifkan JavaScript lalu buka kembali tautan di emailmu.</span></noscript>
    <h1 tabindex="-1"></h1>
    <p id="instructions"></p>
    <form method="post" novalidate hidden>
      <div id="reset" hidden>
        ${passwordField('password', 'minimum strength')}
        <p id="minimum"></p>
        <div id="rating" hidden>
          <meter min="0" max="6" aria-labelledby="strength"></meter>
          <span id="strength" role="status"></span>
        </div>
        ${passwordField('confirm', 'match')}
        <p id="match" role="status"></p>
      </div>
      <div id="forgot" hidden>
        <label id="email-label" for="email"></label>
        <input id="email" type="email" autocomplete="email" required maxlength="254" aria-describedby="error" spellcheck="false" autocapitalize="none">
      </div>
      <p id="error" role="alert"></p>
      <button class="btn btn-primary" type="submit"></button>
    </form>
    <p id="google" hidden></p>
    <a class="btn btn-primary" id="home" href="/" hidden></a>
  </main>
</body>
</html>\n`;
}
