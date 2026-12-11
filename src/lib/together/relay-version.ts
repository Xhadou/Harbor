export const REQUIRED_RELAY_VERSION = 11;
export const HARBOR_PUBLIC_RELAY = "wss://harbor-relay.foreverwillin1.workers.dev";
const PREVIOUS_PUBLIC_RELAYS = /^(?:(?:wss?|https?):\/\/)?pub\.(?:harborcommunity|harbor)\.site\/?$/i;

export function migratePublicRelayUrl(url: string): string {
  return PREVIOUS_PUBLIC_RELAYS.test(url.trim())
    ? HARBOR_PUBLIC_RELAY
    : url;
}

export function relayOutdated(version: number | null | undefined): boolean {
  return version == null || version < REQUIRED_RELAY_VERSION;
}

export function isPublicRelay(url: string): boolean {
  const host = url
    .trim()
    .toLowerCase()
    .replace(/^(wss?|https?):\/\//, "")
    .replace(/\/.*$/, "");
  return host === "harbor-relay.foreverwillin1.workers.dev";
}
