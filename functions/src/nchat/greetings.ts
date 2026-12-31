function pack(packId: string, version: number, entries: Record<string, string>) {
  return Object.entries(entries).map(([name, fileName]) => ({
    stickerId: `nchat.${packId}.${name}.v${version}`, packId, version, fileName,
  }));
}

// Published versions are immutable: previous IDs must still resolve in history.
export const registeredStickers = [
  ...pack("bunny", 1, {
    wave: "Bunny-01-Dadah", jump: "Bunny-02-Lompat", wink: "Bunny-03-Kedip", peek: "Bunny-04-Cilukba",
  }),
];

const classics = [
  "nova:greeting/waving", "nova:greeting/hello", "nova:greeting/happy", "nova:greeting/peek", "nova:greeting/heart",
];
const byId = new Map(registeredStickers.map(item => [item.stickerId, item]));

export function greetingMetadata(stickerId: string) {
  const item = byId.get(stickerId);
  if (!item && !classics.includes(stickerId)) return null;
  const size = item ? 256 : 512;
  return {stickerId, packId: item?.packId ?? "greeting", assetVersion: item?.version ?? 1,
    format: "webp", animated: true, width: size, height: size};
}

export function isNovaGreeting(reference: unknown): boolean {
  return typeof reference === "string" && (byId.has(reference) || classics.includes(reference));
}
