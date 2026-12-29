import { Group } from 'three';
import { GLTFLoader, type GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { gunzip, resources } from '../bridge/resources';

const assets = new WeakMap<Uint8Array, Promise<GLTF>>();
const loader = new GLTFLoader();
const limit = 8 << 20;
const reject = () => new Error('Model Nova World tidak sesuai.');

// GLTFLoader normally also accepts JSON with external buffers, textures and
// extension handlers. Our art pipeline emits only single-buffer binary meshes.
function parse(data: Uint8Array) {
  const bytes = data[0] === 0x1f && data[1] === 0x8b ? gunzip(data, limit) : data;
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
  if (bytes.length < 28 || bytes.length > limit || view.getUint32(0, true) !== 0x46546c67 ||
      view.getUint32(4, true) !== 2 || view.getUint32(8, true) !== bytes.length ||
      view.getUint32(16, true) !== 0x4e4f534a) throw reject();
  const end = 20 + view.getUint32(12, true);
  if (end > 512 * 1024 || end + 8 > bytes.length || view.getUint32(end + 4, true) !== 0x004e4942 ||
      view.getUint32(end, true) + end + 8 !== bytes.length) throw reject();
  const json = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes.subarray(20, end)),
    (key, value) => {
      if (key === 'uri' || key === 'extensions' || key === '__proto__' || key === 'constructor' ||
          key === 'prototype' || key === 'sparse') throw reject();
      return value;
    });
  if (json.asset?.version !== '2.0' || json.buffers?.length !== 1 || json.images || json.textures ||
      json.extensionsUsed || json.extensionsRequired || !Array.isArray(json.nodes) || !Array.isArray(json.meshes) ||
      !Array.isArray(json.accessors) || json.accessors.some((a: { count: number; bufferView: number }) =>
        !Number.isInteger(a.bufferView) || !Number.isInteger(a.count) || a.count < 1 || a.count > limit)) throw reject();
  const buffer = bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength && bytes.buffer instanceof ArrayBuffer
    ? bytes.buffer : Uint8Array.from(bytes).buffer;
  return loader.parseAsync(buffer, '');
}

export async function loadModel(data: Uint8Array): Promise<GLTF> {
  let asset = assets.get(data);
  if (!asset) {
    asset = parse(data);
    assets.set(data, asset);
  }
  return asset;
}

export async function loadLibrary(...paths: string[]) {
  const parts = await Promise.all(paths.map((path) => loadModel(resources.take(path))));
  const library = new Group();
  for (const { scene } of parts) library.add(...scene.children);
  return library;
}
