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

const greetings = new Set([
  "nova:greeting/waving", "nova:greeting/hello", "nova:greeting/happy", "nova:greeting/peek", "nova:greeting/heart",
  ...registeredStickers.map(sticker => sticker.stickerId),
]);

export function isNovaGreeting(reference: unknown): boolean {
  return typeof reference === "string" && greetings.has(reference);
}
