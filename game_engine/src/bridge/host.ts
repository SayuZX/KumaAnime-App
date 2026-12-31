import { resources, type ResourceMessage } from './resources';
import type { Calendar, Online, Peer, Settings, Vital } from '../core/model';
import type { Point } from '../world/atlas';
import type { Encounter } from '../combat/battle';
import type { FieldEvent } from '../world/objects';
import type { Identity, NavigationSave } from '../player/party';

export type Save = {
  version: 1;
  progress: unknown;
  pos: Point & { facing: number };
  vital: Vital;
  settings: Settings;
  clock: Calendar;
  worldSeconds: number;
  cooldowns: Record<string, number>;
  enemies: Record<string, number>;
  combat?: Encounter;
  event?: FieldEvent;
  identity?: Identity;
  navigation?: NavigationSave;
};
type Boot = {
  type: 'boot';
  locale?: string;
  save: Save | null;
  online: Online;
  guest: boolean;
  reduced: boolean;
  saver: boolean;
  highQuality?: boolean;
  spatial?: number[];
};
export type ProfileBadge = { name: string; webp: string };
type Input =
  | Boot
  | { type: 'badges'; badges: ProfileBadge[] }
  | { type: 'viewport'; insets: Record<'top' | 'right' | 'bottom' | 'left', number> }
  | { type: 'online'; online: Partial<Online> }
  | { type: 'pause' | 'resume' | 'back' }
  | { type: 'spatial'; values: number[] }
  | { type: 'disposeAudio' }
  | { type: 'status'; message: string };
type Output =
  | { type: 'ready' | 'loaded' | 'sync' | 'clan' }
  | { type: 'loading'; percent: number; label: string }
  | { type: 'join'; guild: string }
  | { type: 'presence'; pose: Omit<Peer, 'id' | 'name'> }
  | { type: 'error'; message: string }
  | { type: 'haptic'; heavy: boolean }
  | { type: 'photo'; jpeg: string }
  | { type: 'exit' | 'save'; save: Save; logout?: boolean };

declare global {
  interface Window {
    NovaHost?: { postMessage(payload: string): void };
    Nova: { receive: (input: Input | ResourceMessage) => void };
  }
}
const slot = 'nova-world:local:1';
export const native = !!window.NovaHost;
export function send(output: Output) {
  if (window.NovaHost) window.NovaHost.postMessage(JSON.stringify(output));
  else if (output.type === 'save' || output.type === 'exit') {
    try {
      localStorage.setItem(slot, JSON.stringify(output.save));
    } catch {
      return false;
    }
  }
  return true;
}
export function connect(start: (boot: Boot) => void, handle: (message: Exclude<Input, Boot>) => void) {
  let booted = false;
  window.Nova = {
    receive(message) {
      if (message.type === 'resource') {
        if (!booted && native) {
          try {
            resources.receive(message);
          } catch {
            booted = true;
            send({ type: 'error', message: 'Berkas Nova World tidak lengkap.' });
          }
        }
        return;
      }
      if (message.type === 'boot') {
        if (!booted) {
          booted = true;
          start(message);
        }
      } else handle(message);
    },
  };
  if (native) {
    send({ type: 'ready' });
    return;
  }
  let save: Save | null = null;
  try {
    const text = localStorage.getItem(slot);
    if (text !== null) {
      save = JSON.parse(text);
      if (!save || typeof save !== 'object' || !save.progress || typeof save.progress !== 'object' ||
          !('player' in save.progress) || !save.progress.player || typeof save.progress.player !== 'object' ||
          Array.isArray(save.progress.player)) {
        throw new Error('invalid_save');
      }
    }
  } catch {
    throw new Error('Simpanan lokal tidak dapat dibuka. Izinkan penyimpanan situs lalu coba lagi.');
  }
  window.Nova.receive({
    type: 'boot',
    save,
    guest: true,
    reduced: matchMedia('(prefers-reduced-motion: reduce)').matches,
    saver: false,
    online: { name: 'Aira', connected: false, guild: '', board: [], peers: [], calendar: null },
  });
}
export type { Boot, Input };
