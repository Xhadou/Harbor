import { createToggleStore } from "./toggle-store";

const store = createToggleStore();

export const setPlayerConsoleOpen = store.set;
export const togglePlayerConsole = store.toggle;
export const usePlayerConsoleOpen = store.use;

export type ConsoleAction =
  | { kind: "clear" }
  | { kind: "help" }
  | { kind: "get"; name: string }
  | { kind: "set"; name: string; value: string }
  | { kind: "add"; name: string; by: number }
  | { kind: "cycle"; name: string }
  | { kind: "command"; args: string[] };

// The rest of mpv's commands load, save or end things the player keeps track of itself.
const COMMANDS = new Set(["seek", "frame-step", "frame-back-step", "af", "vf", "ao-reload"]);

export const CONSOLE_EXAMPLES = [
  "get video-codec",
  "set deband yes",
  "add contrast 5",
  "cycle deinterlace",
  "seek 30",
  "clear",
] as const;

/** Splits on spaces, keeping quoted parts whole. */
export function consoleWords(line: string): string[] {
  const words: string[] = [];
  for (const m of line.matchAll(/"([^"]*)"|'([^']*)'|(\S+)/g)) words.push(m[1] ?? m[2] ?? m[3]);
  return words;
}

/** What a typed line asks for; null for a line that is not one of ours. */
export function parseConsoleLine(line: string): ConsoleAction | null {
  const [head, ...rest] = consoleWords(line);
  if (!head) return null;
  if (rest.length === 0) {
    if (head === "clear") return { kind: "clear" };
    if (head === "help") return { kind: "help" };
    const pair = /^([\w/-]+)=(.*)$/.exec(head);
    if (pair) return { kind: "set", name: pair[1], value: pair[2] };
    if (COMMANDS.has(head)) return { kind: "command", args: [head] };
    return /^[\w/-]+$/.test(head) ? { kind: "get", name: head } : null;
  }
  switch (head) {
    case "get":
      return rest.length === 1 ? { kind: "get", name: rest[0] } : null;
    case "set":
      return rest.length > 1
        ? { kind: "set", name: rest[0], value: rest.slice(1).join(" ") }
        : null;
    case "add": {
      const by = Number(rest[1] ?? 1);
      return Number.isFinite(by) ? { kind: "add", name: rest[0], by } : null;
    }
    case "cycle":
      return { kind: "cycle", name: rest[0] };
    default:
      return COMMANDS.has(head) ? { kind: "command", args: [head, ...rest] } : null;
  }
}

type Call = (command: string, args: Record<string, unknown>) => Promise<unknown>;

/** Does what the line asked for and answers with one line to show. */
export async function runConsoleAction(
  action: Exclude<ConsoleAction, { kind: "clear" } | { kind: "help" }>,
  call: Call,
): Promise<string> {
  const read = (name: string) => call("mpv_get_property", { name });
  const write = async (name: string, value: string | number) => {
    await call("mpv_set_property", { name, value });
    return `${name} = ${String(await read(name))}`;
  };
  switch (action.kind) {
    case "get":
      return `${action.name} = ${String(await read(action.name))}`;
    case "set":
      return write(action.name, action.value);
    case "add": {
      const now = Number(await read(action.name));
      if (!Number.isFinite(now)) throw new Error(`${action.name} is not a number`);
      return write(action.name, Number((now + action.by).toFixed(4)));
    }
    case "cycle": {
      const now = String(await read(action.name));
      if (now !== "yes" && now !== "no") throw new Error(`${action.name} is not yes or no`);
      return write(action.name, now === "yes" ? "no" : "yes");
    }
    case "command":
      await call("mpv_command", { cmd: action.args });
      return action.args.join(" ");
  }
}

export type LogLine = { from: string; level: string; text: string };

/** One line of mpv's log, "[prefix] level: text". */
export function parseLogLine(line: string): LogLine | null {
  const text = line.trimEnd();
  if (!text.trim()) return null;
  const m = /^\[([^\]]*)\]\s*(\w+):\s?(.*)$/.exec(text);
  return m ? { from: m[1], level: m[2], text: m[3] } : { from: "", level: "info", text };
}

export function isProblem(level: string): boolean {
  return level === "warn" || level === "error" || level === "fatal";
}
