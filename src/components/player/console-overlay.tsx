import { useCallback, useEffect, useRef, useState, type KeyboardEvent } from "react";
import { invoke } from "@tauri-apps/api/core";
import { Eraser, TriangleAlert, X } from "lucide-react";
import { SoftDiv } from "@/components/soft-swap";
import { useT } from "@/lib/i18n";
import {
  CONSOLE_EXAMPLES,
  isProblem,
  parseConsoleLine,
  parseLogLine,
  runConsoleAction,
  type LogLine,
} from "@/lib/player/console";
import { watchEscape } from "@/lib/player/overlay-dismiss";

const POLL_MS = 500;
const KEPT_LINES = 500;

type Line = LogLine & { id: number };

const BTN =
  "flex h-8 items-center gap-1.5 rounded-full px-3 text-[12.5px] font-medium transition-colors";

/** mpv's log over the video, with a line to read and change its options. */
export function ConsoleOverlay({ onClose }: { onClose: () => void }) {
  const t = useT();
  const [lines, setLines] = useState<Line[]>([]);
  const [problemsOnly, setProblemsOnly] = useState(false);
  const [draft, setDraft] = useState("");
  const history = useRef<string[]>([]);
  const historyAt = useRef(0);
  const nextId = useRef(0);
  const list = useRef<HTMLDivElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const following = useRef(true);

  const append = useCallback((added: LogLine[]) => {
    if (added.length === 0) return;
    setLines((cur) =>
      [...cur, ...added.map((line) => ({ ...line, id: nextId.current++ }))].slice(-KEPT_LINES),
    );
  }, []);

  useEffect(() => {
    let offset: number | null = null;
    let timer: number | undefined;
    let stopped = false;
    const poll = async () => {
      try {
        const chunk = await invoke<{ text: string; next: number }>("mpv_log_since", { offset });
        if (stopped) return;
        offset = chunk.next;
        append(
          chunk.text
            .split("\n")
            .map(parseLogLine)
            .filter((line): line is LogLine => line !== null),
        );
      } catch {
        // There is no log until the first video has played.
      }
      if (!stopped) timer = window.setTimeout(poll, POLL_MS);
    };
    void poll();
    return () => {
      stopped = true;
      window.clearTimeout(timer);
    };
  }, [append]);

  useEffect(() => {
    const previous = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    input.current?.focus();
    return () => {
      if (previous?.isConnected) previous.focus();
    };
  }, []);
  useEffect(() => watchEscape(onClose), [onClose]);
  useEffect(() => {
    const el = list.current;
    if (el && following.current) el.scrollTop = el.scrollHeight;
  }, [lines, problemsOnly]);

  const run = async () => {
    const line = draft.trim();
    if (!line) return;
    history.current = [...history.current.filter((h) => h !== line), line];
    historyAt.current = history.current.length;
    setDraft("");
    following.current = true;
    const action = parseConsoleLine(line);
    if (action?.kind === "clear") return setLines([]);
    append([{ from: "", level: "typed", text: `> ${line}` }]);
    if (action?.kind === "help") {
      return append(CONSOLE_EXAMPLES.map((text) => ({ from: "", level: "answer", text })));
    }
    if (!action) {
      return append([
        { from: "", level: "error", text: t("Not a command. Type help for examples.") },
      ]);
    }
    try {
      const text = await runConsoleAction(action, invoke);
      append([{ from: "", level: "answer", text }]);
    } catch (e) {
      append([{ from: "", level: "error", text: e instanceof Error ? e.message : String(e) }]);
    }
  };

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "Enter") {
      e.preventDefault();
      void run();
    } else if (e.key === "ArrowUp" || e.key === "ArrowDown") {
      e.preventDefault();
      const at = historyAt.current + (e.key === "ArrowUp" ? -1 : 1);
      historyAt.current = Math.min(history.current.length, Math.max(0, at));
      setDraft(history.current[historyAt.current] ?? "");
    } else if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      setDraft("");
    } else if (e.key === "`" && !draft) {
      e.preventDefault();
      onClose();
    }
  };

  const shown = problemsOnly ? lines.filter((line) => isProblem(line.level) || !line.from) : lines;

  return (
    <SoftDiv
      role="region"
      data-player-console=""
      aria-label={t("Playback console")}
      data-arrives="rise"
      onClick={(e) => e.stopPropagation()}
      onDoubleClick={(e) => e.stopPropagation()}
      onWheel={(e) => e.stopPropagation()}
      className="pointer-events-auto absolute inset-x-6 top-16 z-40 mx-auto flex h-[38vh] min-h-[220px] max-w-[1100px] flex-col overflow-hidden rounded-2xl bg-canvas/88 text-ink shadow-[0_18px_50px_-15px_rgba(0,0,0,0.7)] backdrop-blur-xl"
    >
      <div className="flex h-12 shrink-0 items-center gap-1 pe-2 ps-5">
        <h2 className="flex-1 text-[14px] font-semibold">{t("Playback console")}</h2>
        <button
          type="button"
          aria-pressed={problemsOnly}
          onClick={() => setProblemsOnly((v) => !v)}
          className={`${BTN} ${
            problemsOnly ? "bg-ink/12 text-ink" : "text-ink-muted hover:bg-ink/8 hover:text-ink"
          }`}
        >
          <TriangleAlert size={14} strokeWidth={2} />
          {t("Problems only")}
        </button>
        <button
          type="button"
          onClick={() => setLines([])}
          className={`${BTN} text-ink-muted hover:bg-ink/8 hover:text-ink`}
        >
          <Eraser size={14} strokeWidth={2} />
          {t("Clear")}
        </button>
        <button
          type="button"
          onClick={onClose}
          aria-label={t("Close")}
          className="flex h-8 w-8 items-center justify-center rounded-full text-ink-muted transition-colors hover:bg-ink/8 hover:text-ink"
        >
          <X size={16} strokeWidth={2} />
        </button>
      </div>
      <div
        ref={list}
        dir="ltr"
        onScroll={(e) => {
          const el = e.currentTarget;
          following.current = el.scrollHeight - el.scrollTop - el.clientHeight < 24;
        }}
        className="min-h-0 flex-1 select-text overflow-y-auto px-5 font-mono text-[12px] leading-[19px]"
      >
        {shown.map((line) => (
          <p key={line.id} className="flex gap-3">
            {line.from && (
              <span className="w-[120px] shrink-0 truncate text-ink-subtle">{line.from}</span>
            )}
            <span
              className={`min-w-0 flex-1 break-words ${
                line.level === "error" || line.level === "fatal"
                  ? "text-danger"
                  : line.level === "warn"
                    ? "text-amber-300"
                    : line.from
                      ? "text-ink-muted"
                      : "text-ink"
              }`}
            >
              {line.text}
            </span>
          </p>
        ))}
      </div>
      <div className="p-3">
        <input
          ref={input}
          dir="ltr"
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={onKeyDown}
          spellCheck={false}
          autoCapitalize="off"
          autoCorrect="off"
          aria-label={t("Playback console")}
          placeholder={t("Type an mpv option, or help")}
          className="h-10 w-full rounded-xl bg-ink/8 px-4 font-mono text-[13px] text-ink outline-none placeholder:text-ink-subtle focus:bg-ink/12"
        />
      </div>
    </SoftDiv>
  );
}
