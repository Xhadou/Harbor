import { shortenRequestUrl } from "./request-log";

/** An address as a log may show it. Guide, addon and API addresses carry logins and keys in
 * their path and query, so only the host and a masked first path part are kept. */
export function urlForLog(url: string): string {
  const { host, path } = shortenRequestUrl(url);
  return host + path;
}

const SCRIPT_POSITION = /^([^?#]+\.(?:[cm]?js|[jt]sx?))(?:\?[^:]*)?((?::\d+){1,2}\W*)$/;

/** A line of the app's own code, as a stack names it. It holds no secret, and without its
 * position a crash report says nothing. */
function ownScriptPosition(address: string): string | null {
  if (typeof location === "undefined" || !address.startsWith(`${location.origin}/`)) return null;
  const parts = SCRIPT_POSITION.exec(address);
  return parts && parts[1] + parts[2];
}

/** A text as a log or a report may show it, with every address in it shortened. */
export function textForLog(text: string): string {
  // Everything up to the next space goes: a password may hold brackets or quotes.
  return text.replace(
    /\b[a-z][a-z0-9+.-]*:\/\/\S+/gi,
    (address) => ownScriptPosition(address) ?? urlForLog(address),
  );
}

/** An error as a log may show it. The native fetch names the full address in its error text. */
export function errorForLog(error: unknown): string {
  return textForLog(error instanceof Error ? `${error.name}: ${error.message}` : String(error));
}
