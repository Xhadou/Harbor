import { answer } from "./answers";

/**
 * Nothing leaves the computer in the demo build. Requests the page makes are answered here or
 * refused, and so are those it asks the native side for. What gets past this file (pictures,
 * styles, sockets) meets the page's own content policy, which allows no other origin
 * (`DEMO_POLICY` in vite.config.ts).
 */

type Invoke = (cmd: string, args?: unknown, options?: unknown) => Promise<unknown>;

declare global {
  interface Window {
    /** Stands in front of the native side; the demo build sends every command through it. */
    __harborDemo?: { invoke: Invoke };
    __TAURI_INTERNALS__?: { invoke: Invoke };
  }
}

/** On Windows this is how Tauri itself carries a command, one `ALLOWED` has already let through. */
const TAURI_ORIGIN = "http://ipc.localhost";

const isWeb = (url: URL) => url.protocol === "http:" || url.protocol === "https:";

/** Where a request is really going: the preview server passes some on under `/api-proxy`. */
function destination(input: string): URL {
  const url = new URL(input, window.location.href);
  const proxied = /^\/api-proxy\/([^/]+)(\/.*)$/.exec(url.pathname);
  return proxied ? new URL(`https://${proxied[1]}${proxied[2]}${url.search}`) : url;
}

function local(url: URL, body: string): { status: number; body: string } {
  const said = answer(url, body);
  return said === null
    ? { status: 404, body: '{"error":"refused by the demo build"}' }
    : { status: 200, body: JSON.stringify(said) };
}

function answerPageRequests(): void {
  const original = window.fetch.bind(window);
  window.fetch = async (input, init) => {
    const url = destination(input instanceof Request ? input.url : String(input));
    const own = url.origin === window.location.origin || url.origin === TAURI_ORIGIN;
    if (!isWeb(url) || own) return original(input, init);
    const body = input instanceof Request ? await input.clone().text() : init?.body;
    const reply = local(url, typeof body === "string" ? body : "");
    return new Response(reply.body, {
      status: reply.status,
      headers: { "content-type": "application/json" },
    });
  };
}

// The window, its events and what kind of computer this is. Everything else could reach the
// network, the disk or a program, so it is refused, as an app without that part would.
const ALLOWED = [
  /^plugin:(event|os|app|path)\|/,
  /^plugin:window\|(?!create$|destroy$)/,
  /^plugin:webview\|set_webview_zoom$/,
  /^(harbor_page_started|harbor_startup_ready|harbor_flush_done)$/,
  /^windows_maximize_button_set$/,
  /^mac_native_(sidebar|toolbar|search)_set$/,
  /^window_fullscreen/,
];

function harborFetch(args: unknown): unknown {
  const request = (args as { args?: { url?: string; body?: string } }).args;
  const reply = local(destination(request?.url ?? ""), request?.body ?? "");
  return {
    ...reply,
    ok: reply.status === 200,
    contentType: "application/json",
    headers: { "content-type": "application/json" },
    url: request?.url,
  };
}

function answerNativeCommands(): void {
  window.__harborDemo = {
    async invoke(cmd, args, options) {
      if (cmd === "harbor_fetch") return harborFetch(args);
      if (ALLOWED.some((allowed) => allowed.test(cmd))) {
        return window.__TAURI_INTERNALS__!.invoke(cmd, args, options);
      }
      throw new Error(`${cmd} is refused by the demo build`);
    },
  };
}

export function stayOffline(): void {
  answerPageRequests();
  answerNativeCommands();
}
