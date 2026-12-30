import { fetch as pluginFetch } from "@tauri-apps/plugin-http";
import { noteUse } from "./counted";

/** Tauri's own web client, with what it fetches counted. It unpacks an answer before it gets
 * here, so a packed one counts as more than came over the line. */
export const fetch: typeof pluginFetch = async (input, init) => {
  const url = typeof input === "string" ? input : input instanceof URL ? input.href : input.url;
  noteUse("other", url, 0, sentSize(url, init));
  const response = await pluginFetch(input, init);
  let head = 0;
  response.headers.forEach((value, name) => {
    head += name.length + value.length + 4;
  });
  noteUse("other", url, head);
  return counted(response, (bytes) => noteUse("other", url, bytes));
};

function sentSize(url: string, init?: RequestInit): number {
  const body = init?.body;
  const size =
    typeof body === "string"
      ? body.length
      : body instanceof URLSearchParams
        ? body.toString().length
        : body instanceof ArrayBuffer || ArrayBuffer.isView(body)
          ? body.byteLength
          : 0;
  return url.length + size;
}

/** The same answer, whose body tells how much of it was read. */
export function counted(response: Response, came: (bytes: number) => void): Response {
  if (!response.body) return response;
  const passed = new Response(
    response.body.pipeThrough(
      new TransformStream<Uint8Array, Uint8Array>({
        transform(chunk, next) {
          came(chunk.byteLength);
          next.enqueue(chunk);
        },
      }),
    ),
    { status: response.status, statusText: response.statusText },
  );
  return dressed(passed, response.url, response.headers);
}

/** A made response has no address, and hides some headers. */
function dressed(response: Response, url: string, headers: Headers): Response {
  const clone = response.clone.bind(response);
  return Object.defineProperties(response, {
    url: { value: url },
    headers: { value: headers },
    clone: { value: () => dressed(clone(), url, new Headers(headers)) },
  });
}
