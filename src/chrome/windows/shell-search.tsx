import { Search } from "lucide-react";
import { useEffect, useRef, type KeyboardEvent } from "react";
import type { NativeSearchKey } from "@/chrome/mac/native-events";
import { useT } from "@/lib/i18n";
import { FIELD_EDIT_EVENT } from "@/lib/keyboard-navigation";
import { shellBus } from "./shell-bus";

type SearchRequest = { text?: string; focused?: boolean };

const KEYS: Partial<Record<string, NativeSearchKey>> = {
  ArrowUp: "ArrowUp",
  ArrowDown: "ArrowDown",
  // On to the results, as from any field with a list under it.
  Tab: "ArrowDown",
  Enter: "Enter",
  Escape: "Escape",
};

/** Whether arrow keys or a gamepad only came to rest on the field, which is not yet searching. */
const restedOn = (input: HTMLInputElement) => input.hasAttribute("data-search-nav-mode");

/**
 * The sidebar's search field. What is typed goes to whichever search the page is offering,
 * and the results are the page's; this only holds the text and the keyboard.
 */
export function ShellSearch({ shown }: { shown: boolean }) {
  const t = useT();
  const field = useRef<HTMLInputElement>(null);
  const searching = useRef(false);

  const begin = () => {
    searching.current = true;
    shellBus.report("search-begin", {});
  };

  useEffect(() => {
    const input = field.current;
    input?.addEventListener(FIELD_EDIT_EVENT, begin);
    return () => input?.removeEventListener(FIELD_EDIT_EVENT, begin);
  }, []);

  useEffect(() => {
    const apply = ({ text, focused }: SearchRequest) => {
      const input = field.current;
      if (!input) return;
      if (text !== undefined && text !== input.value) input.value = text;
      if (focused === true && !input.closest("[inert]")) input.focus({ preventScroll: true });
      if (focused === false) input.blur();
    };
    apply({ text: shellBus.read<SearchRequest>("mac_native_search_set")?.text });
    return shellBus.subscribe((command, payload) => {
      if (command === "mac_native_search_set") apply(payload as SearchRequest);
    });
  }, []);

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (restedOn(e.currentTarget)) return;
    if (e.nativeEvent.isComposing || e.ctrlKey || e.altKey || e.metaKey) return;
    const key = e.key === "Tab" && e.shiftKey ? undefined : KEYS[e.key];
    if (!key) return;
    e.preventDefault();
    e.stopPropagation();
    shellBus.report("search-key", { key, shift: e.shiftKey });
    if (key === "Escape") e.currentTarget.blur();
  };

  return (
    <div className="shell-search" inert={!shown} data-shown={shown || undefined}>
      <label className="shell-search-field">
        <Search aria-hidden size={14} strokeWidth={2.2} />
        <input
          ref={field}
          type="search"
          data-shell-search
          placeholder={t("Search")}
          aria-label={t("Search")}
          autoComplete="off"
          spellCheck={false}
          onChange={(e) => {
            // The mouse takes over a field that was only rested on, and typing goes on in it.
            if (!searching.current) begin();
            shellBus.report("search-text", { text: e.target.value });
          }}
          onFocus={(e) => {
            if (!restedOn(e.currentTarget)) begin();
          }}
          onBlur={() => {
            searching.current = false;
            shellBus.report("search-end", {});
          }}
          onKeyDown={onKeyDown}
        />
      </label>
    </div>
  );
}
