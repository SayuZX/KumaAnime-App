'use strict';

const {exact, text} = require('./nova-access-common.cjs');

const validStickerId = value => typeof value === 'string' && /^[a-zA-Z0-9_-]{1,512}$/.test(value);
const validPackName = value => typeof value === 'string' && /^[a-zA-Z0-9_]{1,64}$/.test(value) && !/^__.*__$/.test(value);
const fields = ['file_id', 'file_unique_id', 'thumbnail_file_id', 'emoji', 'is_animated', 'is_video'];
const sizedFields = [...fields, 'width', 'height'];
const dimension = n => Number.isInteger(n) && n >= 1 && n <= 4096;

function validPack({name, title, stickers}) {
  if (!validPackName(name) || !text(title, 256) || !title.trim() ||
      !Array.isArray(stickers) || !stickers.length || stickers.length > 256) return false;
  const seen = new Set();
  for (const item of stickers) {
    const sized = exact(item, sizedFields) && dimension(item.width) && dimension(item.height);
    if ((!sized && !exact(item, fields)) || !validStickerId(item.file_id) || seen.has(item.file_id) ||
        !validStickerId(item.file_unique_id) || item.file_unique_id.length > 256 ||
        (item.thumbnail_file_id !== '' && !validStickerId(item.thumbnail_file_id)) || !text(item.emoji, 128) ||
        typeof item.is_animated !== 'boolean' || typeof item.is_video !== 'boolean' ||
        (item.is_animated && item.is_video)) return false;
    seen.add(item.file_id);
  }
  return true;
}

module.exports = {validPack, validStickerId, validPackName};
