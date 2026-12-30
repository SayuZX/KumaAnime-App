const search = document.querySelector('.policy-search');
const input = search.querySelector('input');
const status = search.querySelector('[role="status"]');
const article = document.querySelector('#document');
const topics = document.querySelector('#topics');
const normalize = text => text.toLocaleLowerCase(document.documentElement.lang);
search.hidden = false;

if (topics) {
  const links = [...topics.querySelectorAll('.topic')];
  const groups = [...topics.querySelectorAll('section')];
  input.addEventListener('input', () => {
    const query = normalize(input.value.trim());
    for (const link of links) link.hidden = !normalize(link.textContent).includes(query);
    for (const group of groups) group.hidden = !group.querySelector('a:not([hidden])');
    status.textContent = groups.every(group => group.hidden) ? status.dataset.empty : '';
  });
}

if (article) {
  const sections = [...article.querySelectorAll('section')];
  const nav = document.querySelector('.policy-layout nav');
  const links = [...nav.querySelectorAll('a')];
  const jump = document.querySelector('.policy-layout select');
  jump.hidden = false;
  jump.addEventListener('change', () => {
    if (jump.value) location.hash = jump.value;
    jump.value = '';
  });
  const progress = document.querySelector('progress');
  const language = document.querySelector('footer .language');
  const update = () => {
    const rect = article.getBoundingClientRect();
    const offset = parseFloat(getComputedStyle(document.documentElement).scrollPaddingTop);
    const distance = rect.height - innerHeight + offset;
    progress.value = distance <= 0 ? 1 : Math.min(1, Math.max(0, (offset - rect.top) / distance));
    const active = sections.findLast(section => section.getBoundingClientRect().top <= offset + 8);
    for (const link of links) {
      const current = link.hash.slice(1) === active?.id;
      if (current && !link.hasAttribute('aria-current')) link.setAttribute('aria-current', 'location');
      if (!current && link.hasAttribute('aria-current')) link.removeAttribute('aria-current');
    }
  };
  let frame;
  const schedule = () => {
    if (!frame) frame = requestAnimationFrame(() => { frame = null; update(); });
  };
  addEventListener('scroll', schedule, {passive: true});
  addEventListener('resize', schedule);
  new ResizeObserver(schedule).observe(article);
  const keepAnchor = () => {
    language.hash = sections.some(section => `#${section.id}` === location.hash) ? location.hash : '';
  };
  keepAnchor();
  addEventListener('hashchange', keepAnchor);

  const notice = document.querySelector('.copy-status');
  let timer;
  for (const link of article.querySelectorAll('.copy-section')) {
    link.addEventListener('click', async event => {
      event.preventDefault();
      const target = new URL(location.pathname, location.origin);
      target.hash = link.hash;
      try {
        await navigator.clipboard.writeText(target.href);
        notice.textContent = notice.dataset.success;
      } catch {
        location.hash = link.hash;
        notice.textContent = notice.dataset.failure;
      }
      clearTimeout(timer);
      timer = setTimeout(() => { notice.textContent = ''; }, 3000);
    });
  }

  const fields = [...article.querySelectorAll('h1, h2, p, summary')].map(node => [node, node.textContent]);
  let hits = [], cursor = 0;
  const reveal = () => {
    const current = hits[cursor];
    status.textContent = current ? `${cursor + 1}/${hits.length}` : input.value.trim() ? status.dataset.empty : '';
    if (!current) return;
    const details = current.closest('details');
    if (details) details.open = true;
    article.querySelector('mark.active')?.classList.remove('active');
    current.classList.add('active');
    current.scrollIntoView({block: 'center', behavior: 'instant'});
  };
  input.addEventListener('input', () => {
    const query = normalize(input.value.trim());
    hits = [];
    cursor = 0;
    for (const [node, content] of fields) {
      node.replaceChildren();
      let start = 0;
      if (query) {
        const text = normalize(content);
        for (let pos = text.indexOf(query); pos >= 0; pos = text.indexOf(query, start)) {
          const mark = document.createElement('mark');
          mark.textContent = content.slice(pos, pos + query.length);
          node.append(content.slice(start, pos), mark);
          start = pos + query.length;
          hits.push(mark);
        }
      }
      node.append(content.slice(start));
    }
    reveal();
  });
  input.addEventListener('keydown', event => {
    if (event.key !== 'Enter' || !hits.length) return;
    event.preventDefault();
    cursor = (cursor + (event.shiftKey ? -1 : 1) + hits.length) % hits.length;
    reveal();
  });
}

if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('/policy-offline.js').catch(() => {
    // Private browsing and disabled service workers still have the full HTML reader.
  });
}
