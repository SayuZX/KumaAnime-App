import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { playerHeading } from '../src/ui/playerHeading';

const image = (file: string) => readFileSync(new URL(`../../assets/${file}.webp`, import.meta.url)).toString('base64');

test('player heading preserves the selected badge order and escapes custom labels', () => {
  const gold = image('nova_badges_v2/nova_gold');
  const developer = image('nova_badges/nova_profile_developer');
  const html = playerHeading('<Aira>', [
    { name: 'Nova Gold', webp: gold },
    { name: 'Creator "A&B"', webp: developer },
  ]);
  assert.match(html, /<h2>&lt;Aira&gt;<\/h2>/);
  assert.match(html, /alt="Creator &quot;A&amp;B&quot;"/);
  assert.deepEqual([...html.matchAll(/src="data:image\/webp;base64,([^"]+)"/g)].map(match => match[1]), [gold, developer]);
  assert.equal(playerHeading('Aira', []), '<h2>Aira</h2>');
});
