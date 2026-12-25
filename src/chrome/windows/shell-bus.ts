import type {
  NativeEventKind,
  NativeEventPayloads,
  NativeStateCommand,
} from "@/chrome/mac/native-events";

// Where there is no native shell to draw the sidebar and buttons, the page draws them
// itself (`windows-shell.tsx`). The bridges in `chrome/mac` say what to show and listen for
// what was pressed as they do on a Mac; this carries both between them and the page's shell.

export type ShellListener = (command: NativeStateCommand, payload: unknown) => void;

const state = new Map<NativeStateCommand, unknown>();
const listeners = new Set<ShellListener>();

/** The search field is told about its text and its focus one at a time, so both are kept. */
function kept(command: NativeStateCommand, payload: unknown): unknown {
  if (command !== "mac_native_search_set") return payload;
  return { ...(state.get(command) as object | undefined), ...(payload as object) };
}

export const shellBus = {
  /** What a bridge asks the shell to show. Kept, so a shell that mounts later still reads it. */
  push(command: NativeStateCommand, json: string): void {
    const payload: unknown = JSON.parse(json);
    state.set(command, kept(command, payload));
    for (const listener of listeners) listener(command, payload);
  },

  read<T>(command: NativeStateCommand): T | null {
    return (state.get(command) as T | undefined) ?? null;
  },

  subscribe(listener: ShellListener): () => void {
    listeners.add(listener);
    return () => {
      listeners.delete(listener);
    };
  },

  /** What the person did in the shell, as the event the native side would have sent. */
  report<K extends NativeEventKind>(kind: K, payload: NativeEventPayloads[K]): void {
    window.dispatchEvent(new CustomEvent(`mac-native://${kind}`, { detail: payload }));
  },
};
