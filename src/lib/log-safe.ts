import { shortenRequestUrl } from "./request-log";

/** An address as a log may show it. Guide, addon and API addresses carry logins and keys in
 * their path and query, so only the host and a masked first path part are kept. */
export function urlForLog(url: string): string {
  const { host, path } = shortenRequestUrl(url);
  return host + path;
}

/** An error as a log may show it. The native fetch names the full address in its error text. */
export function errorForLog(error: unknown): string {
  const text = error instanceof Error ? `${error.name}: ${error.message}` : String(error);
  // Everything up to the next space goes: a password may hold brackets or quotes.
  return text.replace(/\b[a-z][a-z0-9+.-]*:\/\/\S+/gi, urlForLog);
}
