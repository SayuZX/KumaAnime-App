const greetings = [
  "nova:greeting/waving", "nova:greeting/hello", "nova:greeting/happy", "nova:greeting/peek", "nova:greeting/heart",
];

export function isNovaGreeting(reference: unknown): boolean {
  return typeof reference === "string" && greetings.includes(reference);
}
