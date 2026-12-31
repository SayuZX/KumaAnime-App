'use strict';

// node tool/launcher_icons/import.cjs <Nova-Premium-Icons.zip> [--assets-only]
const {execFileSync} = require('node:child_process');
const {readFileSync, writeFileSync, mkdirSync} = require('node:fs');
const {resolve, dirname} = require('node:path');
const assert = require('node:assert/strict');

const zip = resolve(process.argv[2]);
const root = resolve(__dirname, '../..');
const read = path => readFileSync(resolve(root, path), 'utf8');
function save(path, data) {
  const file = resolve(root, path);
  mkdirSync(dirname(file), {recursive: true});
  writeFileSync(file, data);
}
const json = data => JSON.stringify(data, null, 2) + '\n';
function member(path) {
  return execFileSync('unzip', ['-p', zip, `Nova-Premium-Icons/${path}`], {maxBuffer: 16 << 20});
}
function convert(input, ...args) {
  return execFileSync('magick', ['png:-', '-strip', '-alpha', 'off', ...args], {input, maxBuffer: 16 << 20});
}
const themes = {Onyx: 'Black & Gold', Sakura: 'Rose Quartz', Jade: 'Emerald & Gold',
  Aurora: 'Holographic', Glacier: 'Sapphire Glass'};
const catalog = JSON.parse(member('catalog.json'));
const ids = new Set();
const resources = 'android/app/src/main/res';
for (const icon of catalog.icons) {
  const {id, name, master, preview} = icon;
  assert(/^nova_premium_[a-z][a-z0-9_]*$/.test(id) && !ids.has(id));
  assert(icon.requiresPremium === true && icon.isDefault === false && name);
  assert.equal(master, `png-1024/${id}.png`);
  assert.equal(preview, `preview/${id}.webp`);
  assert.equal(icon.androidResource, `@mipmap/${id}`);
  ids.add(id);
  icon.theme ??= themes[name] ?? name;
  save(`assets/launcher_icons/${preview}`, member(preview));
  const original = member(master);
  const ios = `ios/Runner/Assets.xcassets/${id}.appiconset`;
  save(`${ios}/${id}.png`, convert(original, 'png24:-'));
  save(`${ios}/Contents.json`, json({
    images: [{filename: `${id}.png`, idiom: 'universal', platform: 'ios', size: '1024x1024'}],
    info: {author: 'xcode', version: 1},
  }));
  for (const density of ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
    const variant = member(`android/res/mipmap-${density}/${id}.png`);
    save(`${resources}/mipmap-${density}/${id}.webp`, convert(variant, '-quality', '94', 'webp:-'));
  }
  // Android masks the middle 72 dp of a 108 dp layer. Extend just the edges
  // for parallax; keep the entire logo in the viewport on round launchers.
  save(`${resources}/mipmap-xxxhdpi/${id}_layer.webp`, convert(original, '-resize', '288x288',
    '-virtual-pixel', 'edge', '-set', 'option:distort:viewport', '432x432-72-72',
    '-distort', 'SRT', '0', '+repage', '-quality', '94', 'webp:-'));
  save(`${resources}/mipmap-anydpi-v26/${id}.xml`, `<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@android:color/black" />
    <foreground android:drawable="@mipmap/${id}_layer" />
    <monochrome>
        <inset android:drawable="@drawable/ic_launcher_foreground" android:inset="16%" />
    </monochrome>
</adaptive-icon>
`);
}
catalog.icons.unshift({id: 'default', name: 'Default', theme: 'Original Nova', requiresPremium: false,
  isDefault: true, preview: 'webp/default.webp', androidResource: '@mipmap/ic_launcher'});
save('assets/launcher_icons/catalog.json', json(catalog));

// Never rename an existing component: launcher shortcuts and enabled overrides
// use its identity, including across delta updates. New aliases use the slug.
if (!process.argv.includes('--assets-only')) {
  const android = 'android/app/src/main/AndroidManifest.xml';
  const xcode = 'ios/Runner.xcodeproj/project.pbxproj';
  let manifest = read(android);
  const aliases = manifest.match(/<activity-alias\s[^]*?<\/activity-alias>/g);
  const template = aliases.find(alias => alias.includes('android:icon="@mipmap/nova_premium_'));
  assert(template, 'No premium alias template');
  for (const id of ids) {
    if (manifest.includes(`android:icon="@mipmap/${id}"`)) continue;
    const alias = `.Launcher_${id}`;
    const entry = template.replace(/android:name="\.Launcher[^"]+"/, `android:name="${alias}"`)
      .replace(/@mipmap\/nova_premium_\w+/, `@mipmap/${id}`);
    manifest = manifest.replace(template, `${entry}\n        ${template}`);
  }
  const project = read(xcode);
  const setting = /ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "([^"]*)";/g;
  assert(setting.test(project), 'Missing alternate icon build setting');
  save(android, manifest);
  save(xcode, project.replace(setting, (_, current) => {
    const names = new Set([...current.split(/\s+/), ...ids]);
    return `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "${[...names].join(' ')}";`;
  }));
}
