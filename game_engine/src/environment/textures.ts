import * as T from 'three';
import { textures } from '../bridge/resources';
import { brushSize, brushPixels, terrainSize } from '../shaders/brush';
import type { Graphics } from '../graphics/presets/index';

function texture(astc: boolean, source: Uint8Array, width: number, size: number) {
  let map: T.Texture;
  if (astc) {
    const levels = [];
    if (size === terrainSize && textures.detail) {
      levels.push({ width: size, height: size, data: textures.detail });
    }
    for (let n = width, start = 0; n >= 1; n >>= 1) {
      const end = start + Math.ceil(n / 4) ** 2 * 16;
      if (n <= size) levels.push({ width: n, height: n, data: source.subarray(start, end) });
      start = end;
    }
    map = new T.CompressedTexture(levels, size, size, T.RGBA_ASTC_4x4_Format);
  } else {
    map = new T.DataTexture(brushPixels(size, source === textures.terrain), size, size);
    map.generateMipmaps = true;
  }
  map.wrapS = map.wrapT = T.RepeatWrapping;
  map.magFilter = T.LinearFilter;
  map.minFilter = T.LinearMipmapLinearFilter;
  map.needsUpdate = true;
  return map;
}

const sizes = [32, 64, 128, 256, 512];
const hdSizes = [64, 128, 256, 512, terrainSize];
export class PaintTextures {
  readonly brush: T.Texture;
  readonly layers: T.IUniform<T.Texture>;
  private size = 0;

  constructor(private readonly astc: boolean) {
    this.brush = texture(astc, textures.brush, brushSize, brushSize);
    this.layers = { value: this.brush };
  }

  configure(g: Graphics) {
    const requested = textures.high && g.hd ? hdSizes[g.texture] : sizes[g.texture];
    const size = textures.detail ? requested : Math.min(requested, terrainSize / 2);
    if (size !== this.size) {
      if (this.size) this.layers.value.dispose();
      this.layers.value = texture(this.astc, textures.terrain, terrainSize / 2, size);
      this.size = size;
    }
    const map = this.layers.value;
    if (map.anisotropy !== g.anisotropy) {
      map.anisotropy = g.anisotropy;
      map.needsUpdate = true;
    }
  }

  dispose() {
    this.brush.dispose();
    if (this.size) this.layers.value.dispose();
  }
}
