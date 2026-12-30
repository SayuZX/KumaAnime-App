import type { ProfileBadge } from '../bridge/host';
import { escape } from './design';

export function playerHeading(name: string, badges: readonly ProfileBadge[]) {
  const heading = `<h2>${escape(name)}</h2>`;
  if (!badges.length) return heading;
  const icons = badges.map(({ name, webp }) =>
    `<img width="22" height="22" alt="${escape(name)}" src="data:image/webp;base64,${escape(webp)}">`,
  ).join('');
  return `<div class="player-heading">${heading}<span class="player-badges">${icons}</span></div>`;
}
