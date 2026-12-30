import { PNG } from 'pngjs';
import jsQR from 'jsqr';

const maxBytes = 256 * 1024;
const pngHeader = Buffer.from('89504e470d0a1a0a0000000d49484452', 'hex');

function requireValid(ok) {
  if (!ok) throw new Error('payment_unverified');
}

async function download(url, transaction, fetchImpl) {
  // Never forward AXIOM credentials to a location supplied by an invoice.
  requireValid(typeof transaction === 'string' && /^[a-zA-Z0-9_-]{1,128}$/.test(transaction));
  requireValid(url === `https://api.midtrans.com/v2/qris/${transaction}/qr-code`);
  const response = await fetchImpl(url, {
    redirect: 'error', signal: AbortSignal.timeout(5000), headers: { Accept: 'image/png' },
  });
  requireValid(response.status === 200 && response.headers.get('content-type')?.split(';')[0] === 'image/png');
  const chunks = [];
  let length = 0;
  for await (const chunk of response.body) {
    length += chunk.length;
    requireValid(length <= maxBytes);
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, length);
}

export async function decodeQrImage(source, fetchImpl = fetch) {
  let bytes;
  if (source.qr_image_url) {
    bytes = await download(source.qr_image_url, source.transaction_id, fetchImpl);
  } else {
    const encoded = source.qr_base64 ?? source.qris_base64;
    requireValid(typeof encoded === 'string');
    const text = encoded.replace(/^data:image\/png;base64,/, '');
    requireValid(text.length <= 4 * Math.ceil(maxBytes / 3) && text.length % 4 === 0 && /^[A-Za-z0-9+/]+={0,2}$/.test(text));
    bytes = Buffer.from(text, 'base64');
  }
  requireValid(bytes.length <= maxBytes && bytes.length > 32 && bytes.subarray(0, 16).equals(pngHeader));
  const width = bytes.readUInt32BE(16);
  const height = bytes.readUInt32BE(20);
  requireValid(width >= 64 && height >= 64 && width <= 1024 && height <= 1024 && bytes[28] === 0);
  const image = PNG.sync.read(bytes, { checkCRC: true });
  const pixels = new Uint8ClampedArray(image.data.buffer, image.data.byteOffset, image.data.byteLength);
  const qr = jsQR(pixels, width, height, { inversionAttempts: 'dontInvert' });
  requireValid(qr?.data);
  return qr.data;
}
