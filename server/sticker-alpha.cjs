'use strict';

const {execFile} = require('node:child_process');
const {createHash} = require('node:crypto');
const {mkdtemp, readdir, readFile, rm, writeFile} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {delimiter, join} = require('node:path');
const {promisify} = require('node:util');

const run = promisify(execFile);
const pending = new Map();
const maxOutput = 3 * 1024 * 1024;
const toolPath = [join(__dirname, 'sticker-tools', 'bin'), process.env.PATH].filter(Boolean).join(delimiter);

// Android video surfaces discard VP9's auxiliary alpha plane. Decode only
// Telegram's bounded sticker stream, never a client path or remote URL.
async function encode(bytes) {
  const dir = await mkdtemp(join(tmpdir(), 'nova-alpha-'));
  const options = {cwd: dir, timeout: 8000, maxBuffer: 65536, killSignal: 'SIGKILL', env: {PATH: toolPath}};
  try {
    await writeFile(join(dir, 'source.webm'), bytes);
    const {stdout} = await run('ffprobe', ['-v','error','-protocol_whitelist','file','-f','matroska',
      '-select_streams','v:0','-show_entries','stream=codec_name,width,height:stream_tags=alpha_mode',
      '-of','json','source.webm'], options);
    const [info] = JSON.parse(stdout).streams;
    if (!info || info.width > 512 || info.height > 512 || !['vp8','vp9'].includes(info.codec_name)) {
      throw new Error('invalid_video_sticker');
    }
    if (info.tags?.alpha_mode !== '1') return bytes;
    const decoder = info.codec_name === 'vp9' ? 'libvpx-vp9' : 'libvpx';
    await run('ffmpeg', ['-v','error','-nostdin','-threads','1','-protocol_whitelist','file',
      '-f','matroska','-c:v',decoder,'-i','source.webm','-map','0:v:0','-threads','1',
      '-vf',"fps=20,scale='min(iw,320)':'min(ih,320)':force_original_aspect_ratio=decrease:flags=bilinear,format=rgba",
      '-frames:v','60','frame%02d.png'], options);
    const frames = (await readdir(dir)).filter(name => /^frame\d\d\.png$/.test(name)).sort();
    if (!frames.length) throw new Error('empty_video_sticker');
    await run('img2webp', ['-lossy','-q','75','-loop','0','-d','50', ...frames, '-o','animated.webp'], options);
    const output = await readFile(join(dir, 'animated.webp'));
    if (!output.length || output.length > maxOutput) throw new Error('invalid_sticker_size');
    return output;
  } finally {
    await rm(dir, {recursive: true, force: true});
  }
}

function stickerVideo(bytes) {
  const key = createHash('sha256').update(bytes).digest('hex');
  if (pending.has(key)) return pending.get(key);
  // The gateway and its codec children share a 192 MiB service limit.
  if (pending.size) return null;
  const conversion = encode(bytes).catch(error => {
    // Older deployments may not yet include the optional conversion tools.
    // A usable original is preferable to breaking all existing WebM packs.
    if (error.code === 'ENOENT') return bytes;
    throw error;
  }).finally(() => pending.delete(key));
  pending.set(key, conversion);
  return conversion;
}

module.exports = {stickerVideo};
