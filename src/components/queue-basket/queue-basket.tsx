import { leaveSoftly } from "@/lib/soft-leave";
import { ListVideo, Play, Trash2, X } from "lucide-react";
import { SoftDiv } from "@/components/soft-swap";
import { useCallback, useEffect, useId, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useStartQueue } from "@/hooks/use-start-queue";
import { useT } from "@/lib/i18n";
import {
  QUEUE_OPEN_EVENT,
  queueClear,
  queueHistoryClear,
  queueRemove,
  queueReorder,
  useQueue,
  useQueueHistory,
  useQueueResumeItem,
  useQueueShows,
} from "@/lib/queue";
import { useSettings } from "@/lib/settings";
import { usePlayerNavigation } from "@/lib/view";
import "./queue-basket.css";
import { collapseRow } from "./collapse-row";
import { QueueHistoryPanel } from "./queue-history-panel";
import { QueueRowArt } from "./queue-row-art";
import { QueueShowsPanel } from "./queue-shows-panel";
import { useQueueNewEpisodes } from "@/hooks/use-queue-new-episodes";
import { useQueueSurface } from "@/hooks/use-queue-surface";
import { useQueueGesture, type QueueDragPoint } from "./use-queue-gesture";

type Panel = "queue" | "history" | "shows";

export function QueueBasket() {
  useQueueNewEpisodes();
  const visible = useQueueSurface();

  return visible ? <QueueBasketContent /> : null;
}

function QueueBasketContent() {
  const t = useT();
  const queue = useQueue();
  const resumeItem = useQueueResumeItem();
  const hasStartedQueue = resumeItem !== null;
  const previewPoster = resumeItem?.meta.poster;
  const [failedPoster, setFailedPoster] = useState<string | null>(null);
  const startQueue = useStartQueue();
  const [open, setOpen] = useState(false);
  const [confirmClear, setConfirmClear] = useState(false);
  const dialogRef = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const dialogId = useId();
  const reorderHintId = useId();
  const [announcement, setAnnouncement] = useState("");
  const hasItems = queue.length > 0;
  const history = useQueueHistory();
  const shows = useQueueShows();
  const [panel, setPanel] = useState<Panel>("queue");
  const hasMore = history.length > 0 || shows.length > 0;
  const { settings } = useSettings();
  const { openPicker } = usePlayerNavigation();
  const listRef = useRef<HTMLOListElement>(null);
  const rowRefs = useRef(new Map<string, HTMLLIElement>());
  const queueRef = useRef(queue);
  queueRef.current = queue;

  const [dragId, setDragId] = useState<string | null>(null);
  const dragRef = useRef<{
    id: string;
    x: number;
    y: number;
    destination: number | null;
  } | null>(null);
  const scrollFrame = useRef(0);
  const dragPreviewRef = useRef<HTMLDivElement | null>(null);
  const dragOffsetRef = useRef({ x: 0, y: 0 });
  const dragSlotsRef = useRef<{ id: string; top: number; height: number }[]>([]);

  const cancelDrag = useCallback(() => {
    for (const row of rowRefs.current.values()) {
      row.style.transition = "";
      row.style.transform = "";
    }

    dragSlotsRef.current = [];
    dragPreviewRef.current?.remove();
    dragPreviewRef.current = null;
    cancelAnimationFrame(scrollFrame.current);
    scrollFrame.current = 0;
    dragRef.current = null;
    setDragId(null);
  }, []);

  const updateDropPosition = () => {
    const drag = dragRef.current;
    const list = listRef.current;
    const slots = dragSlotsRef.current;
    if (!drag || !list || !slots.length) return;

    const bounds = list.getBoundingClientRect();
    const outside =
      drag.x < bounds.left ||
      drag.x > bounds.right ||
      drag.y < bounds.top ||
      drag.y > bounds.bottom;

    const from = slots.findIndex((slot) => slot.id === drag.id);
    if (from < 0) return;

    let destination: number | null = null;

    if (!outside) {
      const pointerY = drag.y - bounds.top + list.scrollTop;
      const index = slots.findIndex((slot) => pointerY < slot.top + slot.height / 2);
      destination = index < 0 ? slots.length : index;
    }

    drag.destination = destination;

    const next = slots.map((slot) => slot.id);

    if (destination !== null) {
      const insertAt = from < destination ? destination - 1 : destination;
      next.splice(from, 1);
      next.splice(insertAt, 0, drag.id);
    }

    // Compute the new layout using each row's own height.
    const gap = slots.length > 1 ? slots[1].top - slots[0].top - slots[0].height : 0;

    const heights = new Map(slots.map((slot) => [slot.id, slot.height]));
    const nextTops = new Map<string, number>();
    let top = slots[0].top;

    for (const id of next) {
      nextTops.set(id, top);
      top += (heights.get(id) ?? 0) + gap;
    }

    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    for (const slot of slots) {
      if (slot.id === drag.id) continue;

      const row = rowRefs.current.get(slot.id);
      if (!row) continue;

      const shift = (nextTops.get(slot.id) ?? slot.top) - slot.top;

      row.style.transition = reducedMotion ? "none" : "transform 190ms cubic-bezier(0.2,0.9,0.2,1)";
      row.style.transform = shift ? `translateY(${shift}px)` : "";
    }
  };

  const scrollWhileDragging = () => {
    const drag = dragRef.current;
    const list = listRef.current;
    if (!drag || !list) return;

    const rect = list.getBoundingClientRect();
    const edge = 44;
    let speed = 0;

    if (drag.y < rect.top + edge) {
      speed = -Math.min(12, (rect.top + edge - drag.y) / 3);
    } else if (drag.y > rect.bottom - edge) {
      speed = Math.min(12, (drag.y - rect.bottom + edge) / 3);
    }

    if (speed !== 0) {
      list.scrollTop += speed;
      updateDropPosition();
    }

    scrollFrame.current = requestAnimationFrame(scrollWhileDragging);
  };

  const movePreview = (x: number, y: number) => {
    const preview = dragPreviewRef.current;
    if (!preview) return;

    preview.style.transform =
      `translate3d(${x - dragOffsetRef.current.x}px, ` + `${y - dragOffsetRef.current.y}px, 0)`;

    const bounds = listRef.current?.getBoundingClientRect();
    const outside =
      bounds != null &&
      (x < bounds.left || x > bounds.right || y < bounds.top || y > bounds.bottom);

    preview.dataset.outside = outside ? "true" : "false";
  };

  const startDrag = ({ row, id, x, y }: QueueDragPoint) => {
    const dialog = dialogRef.current;
    if (!dialog) return;

    cancelDrag();

    const list = listRef.current;
    if (!list) return;

    const listRect = list.getBoundingClientRect();

    dragSlotsRef.current = queueRef.current.map((item) => {
      const element = rowRefs.current.get(item.id)!;
      const bounds = element.getBoundingClientRect();

      return {
        id: item.id,
        top: bounds.top - listRect.top + list.scrollTop,
        height: bounds.height,
      };
    });

    const rect = row.getBoundingClientRect();
    const preview = document.createElement("div");
    preview.className = `${row.className} queue-basket-drag-preview`;
    preview.setAttribute("aria-hidden", "true");
    preview.setAttribute("inert", "");

    for (const child of row.childNodes) {
      preview.appendChild(child.cloneNode(true));
    }

    preview.querySelectorAll("[id]").forEach((element) => {
      element.removeAttribute("id");
    });
    preview.querySelectorAll<HTMLElement>("button").forEach((button) => {
      button.style.visibility = "hidden";
    });

    preview.style.width = `${rect.width}px`;
    preview.style.height = `${rect.height}px`;

    dragOffsetRef.current = {
      x: x - rect.left,
      y: y - rect.top,
    };
    dragPreviewRef.current = preview;

    // Keep the preview inside the modal's top layer.
    dialog.appendChild(preview);

    dragRef.current = {
      id,
      x,
      y,
      destination: null,
    };

    movePreview(x, y);
    setDragId(id);
    updateDropPosition();
    scrollFrame.current = requestAnimationFrame(scrollWhileDragging);
  };

  const moveDrag = ({ x, y }: QueueDragPoint) => {
    const drag = dragRef.current;
    if (!drag) return;

    drag.x = x;
    drag.y = y;
    movePreview(x, y);
    updateDropPosition();
  };

  const finishDrag = ({ x, y }: QueueDragPoint) => {
    const drag = dragRef.current;
    if (!drag) return;

    const bounds = listRef.current?.getBoundingClientRect();
    const outside =
      bounds != null &&
      (x < bounds.left || x > bounds.right || y < bounds.top || y > bounds.bottom);

    drag.x = x;
    drag.y = y;
    updateDropPosition();

    const current = queueRef.current;
    const from = current.findIndex((item) => item.id === drag.id);
    const destination = drag.destination;
    const id = drag.id;

    cancelDrag();

    if (from < 0 || !bounds) return;

    if (outside) {
      queueRemove(id);
      return;
    }

    if (destination == null) return;

    const insertAt = from < destination ? destination - 1 : destination;
    if (insertAt === from) return;

    const ids = current.map((item) => item.id).filter((itemId) => itemId !== id);
    ids.splice(insertAt, 0, id);
    queueReorder(ids);
  };

  const gesture = useQueueGesture({
    enabled: open && hasItems && panel === "queue",
    version: queue,
    listRef,
    start: startDrag,
    move: moveDrag,
    finish: finishDrag,
    cancel: cancelDrag,
  });

  useEffect(() => {
    if (!open || !hasItems || panel !== "queue") cancelDrag();
  }, [open, hasItems, panel, cancelDrag]);

  // The queue button is only there while something is queued; the title menu opens the rest.
  useEffect(() => {
    const openMore = () => {
      setPanel(shows.length > 0 ? "shows" : "history");
      setOpen(true);
    };
    window.addEventListener(QUEUE_OPEN_EVENT, openMore);
    return () => window.removeEventListener(QUEUE_OPEN_EVENT, openMore);
  }, [shows.length]);

  const hadItems = useRef(hasItems);
  useEffect(() => {
    if (hadItems.current && !hasItems && panel === "queue") setOpen(false);
    hadItems.current = hasItems;
  }, [hasItems, panel]);

  useEffect(() => {
    return () => {
      cancelAnimationFrame(scrollFrame.current);
      dragPreviewRef.current?.remove();
      dragPreviewRef.current = null;
      dragRef.current = null;
    };
  }, []);

  useEffect(() => {
    if (!open) setConfirmClear(false);

    const dialog = dialogRef.current;
    if (!dialog) return;

    if (open && !dialog.open) {
      dialog.showModal();
      // The panel takes focus itself, so no button opens with a ring around it.
      dialog.focus();
    }
    if (!open && dialog.open) {
      leaveSoftly(dialog);
      dialog.close();
    }
  }, [open]);

  if (!hasItems && !hasMore && !open) return null;

  const upNext = resumeItem ?? queue[0];

  const removeItem = (id: string) =>
    collapseRow(rowRefs.current.get(id), () => {
      queueRemove(id);
      if (queueRef.current.length > 1) dialogRef.current?.focus();
    });

  const showPanel = (next: Panel) => {
    gesture.cancel();
    setConfirmClear(false);
    setPanel(next);
  };

  const closePanel = () => {
    const dialog = dialogRef.current;
    if (dialog?.open) {
      leaveSoftly(dialog);
      dialog.close();
    }
    setOpen(false);
  };

  const clearAll = () => {
    setConfirmClear(false);
    if (panel === "history") {
      queueHistoryClear();
      return;
    }
    closePanel();
    queueClear();
  };

  const canClear = panel === "queue" ? hasItems : panel === "history" && history.length > 0;
  const tabs: { panel: Panel; label: string }[] = [
    { panel: "queue", label: t("Queue") },
    { panel: "history", label: t("Finished") },
    { panel: "shows", label: t("Shows") },
  ];

  const footerButton =
    "flex min-h-11 items-center justify-center gap-2 rounded-xl px-5 py-2.5 " +
    "text-sm font-semibold transition-colors " +
    "focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2";

  const iconButton =
    "flex size-9 shrink-0 items-center justify-center rounded-lg " +
    "text-ink-subtle transition-colors hover:bg-raised hover:text-ink " +
    "disabled:cursor-not-allowed disabled:opacity-30 " +
    "focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2";

  return createPortal(
    <>
      {hasItems && (
        <button
          type="button"
          onClick={() => {
            setPanel("queue");
            setOpen(true);
          }}
          title={t("Your queue")}
          aria-label={`${t("Your queue")} · ${t("{count} in queue", {
            count: queue.length,
          })}`}
          aria-haspopup="dialog"
          aria-expanded={open}
          aria-controls={dialogId}
          className="queue-basket-trigger"
        >
          <span className="queue-basket-trigger-content">
            <span
              className="queue-basket-trigger-poster"
              data-placeholder={!previewPoster || failedPoster === previewPoster}
              aria-hidden="true"
            >
              {previewPoster && failedPoster !== previewPoster ? (
                <img
                  key={previewPoster}
                  src={previewPoster}
                  alt=""
                  draggable={false}
                  onError={() => setFailedPoster(previewPoster)}
                />
              ) : (
                <ListVideo size={20} />
              )}
            </span>

            <span className="queue-basket-trigger-label">{t("Queue")}</span>

            <span className="queue-basket-count" aria-hidden="true">
              {queue.length}
            </span>
          </span>
        </button>
      )}

      <dialog
        ref={dialogRef}
        id={dialogId}
        aria-labelledby={titleId}
        onCancel={() => {
          gesture.cancel();
          setOpen(false);
        }}
        onClose={() => setOpen(false)}
        tabIndex={-1}
        className="queue-basket-dialog rounded-2xl border border-edge bg-canvas p-0 text-ink shadow-2xl outline-none"
      >
        <div className="flex max-h-[min(80dvh,680px)] flex-col">
          <header className="flex items-center justify-between gap-4 border-b border-edge px-5 py-4">
            <div>
              <h2 id={titleId} className="text-lg font-semibold">
                {t("Your queue")}
              </h2>
              <p className="mt-1 text-sm text-ink-subtle">
                {t("{count} in queue", { count: queue.length })}
              </p>
            </div>
            <div className="flex items-center gap-1">
              {canClear && (
                <SoftDiv data-arrives="">
                  <button
                    type="button"
                    onClick={() => {
                      gesture.cancel();
                      setConfirmClear(true);
                    }}
                    disabled={confirmClear}
                    className="h-9 rounded-lg px-3 text-sm font-medium text-ink-subtle transition-colors hover:bg-red-500/10 hover:text-red-400 disabled:opacity-30 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2"
                  >
                    {t("Clear")}
                  </button>
                </SoftDiv>
              )}
              <button
                type="button"
                className={iconButton}
                aria-label={t("Close")}
                onClick={closePanel}
              >
                <X size={20} aria-hidden="true" />
              </button>
            </div>
          </header>

          {(hasMore || panel !== "queue") && (
            <div className="flex shrink-0 gap-1 px-3 pt-3">
              {tabs.map((tab) => (
                <button
                  key={tab.panel}
                  type="button"
                  aria-pressed={panel === tab.panel}
                  onClick={() => showPanel(tab.panel)}
                  className={`h-8 rounded-lg px-3 text-sm font-medium transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 ${
                    panel === tab.panel
                      ? "bg-raised text-ink"
                      : "text-ink-subtle hover:bg-raised/60 hover:text-ink"
                  }`}
                >
                  {tab.label}
                </button>
              ))}
            </div>
          )}

          <p id={reorderHintId} className="sr-only">
            {t("Move up")}: Alt + ↑. {t("Move down")}: Alt + ↓.
          </p>
          <p aria-live="polite" aria-atomic="true" className="sr-only">
            {announcement}
          </p>
          {panel !== "queue" && (
            <div key={panel} data-arrives="" className="flex min-h-0 flex-1 flex-col">
              {panel === "history" ? (
                <QueueHistoryPanel
                  onPlay={(item) => {
                    setOpen(false);
                    openPicker(item.meta, item.episode, {
                      autoPlay: settings.instantPlay,
                      resume: true,
                    });
                  }}
                />
              ) : (
                <QueueShowsPanel buttonClass={iconButton} />
              )}
            </div>
          )}
          {panel === "queue" && !hasItems && (
            <p data-arrives="" className="px-6 py-14 text-center text-sm text-ink-subtle">
              {t("Your queue is empty.")}
            </p>
          )}
          {panel === "queue" && hasItems && (
            <ol
              ref={listRef}
              data-arrives=""
              className="min-h-0 flex-1 space-y-2 overflow-y-auto p-3"
            >
              {queue.map((item, index) => (
                <li
                  key={item.id}
                  tabIndex={0}
                  aria-describedby={reorderHintId}
                  aria-keyshortcuts="Alt+ArrowUp Alt+ArrowDown"
                  data-queue-item-id={item.id}
                  onPointerDown={(event) => gesture.onPointerDown(event, item.id)}
                  onPointerMove={gesture.onPointerMove}
                  onPointerUp={gesture.onPointerUp}
                  onPointerCancel={gesture.onPointerCancel}
                  onLostPointerCapture={gesture.onPointerCancel}
                  onContextMenu={(event) => event.preventDefault()}
                  onKeyDown={(event) => {
                    if (event.target !== event.currentTarget) return;
                    if (event.key === "Escape" && dragRef.current) {
                      event.preventDefault();
                      event.stopPropagation();
                      gesture.cancel();
                      return;
                    }
                    if (
                      !event.altKey ||
                      event.ctrlKey ||
                      event.metaKey ||
                      event.shiftKey ||
                      (event.key !== "ArrowUp" && event.key !== "ArrowDown")
                    )
                      return;
                    event.preventDefault();
                    event.stopPropagation();
                    gesture.cancel();
                    const target = index + (event.key === "ArrowUp" ? -1 : 1);
                    if (target < 0 || target >= queue.length) return;
                    const ids = queue.map((entry) => entry.id);
                    [ids[index], ids[target]] = [ids[target], ids[index]];
                    queueReorder(ids);
                    setAnnouncement(`${item.meta.name}: ${target + 1} / ${queue.length}`);
                    event.currentTarget.scrollIntoView({ block: "nearest" });
                  }}
                  ref={(node) => {
                    if (node) rowRefs.current.set(item.id, node);
                    else rowRefs.current.delete(item.id);
                  }}
                  data-dragging={dragId === item.id || undefined}
                  className="queue-basket-row relative flex items-center gap-3 rounded-xl bg-raised p-3 cursor-grab select-none touch-pan-y active:cursor-grabbing focus-visible:outline focus-visible:outline-2 focus-visible:outline-accent"
                >
                  <QueueRowArt
                    item={item}
                    label={t("Play {name}", { name: item.meta.name })}
                    onPlay={() => {
                      if (startQueue({ item })) setOpen(false);
                    }}
                  />

                  <div className="min-w-0 flex-1">
                    {item.id === upNext?.id && (
                      <p className="mb-0.5 text-[11px] font-semibold uppercase tracking-wide text-accent">
                        {t("Up next")}
                      </p>
                    )}
                    <p className="line-clamp-1 text-sm font-semibold">{item.meta.name}</p>
                    {item.episode && (
                      <p className="mt-0.5 line-clamp-1 text-xs text-ink-subtle">
                        {`S${item.episode.imdbSeason ?? item.episode.season} · E${item.episode.imdbEpisode ?? item.episode.episode}`}
                        {item.episode.name ? ` · ${item.episode.name}` : ""}
                      </p>
                    )}
                  </div>

                  <button
                    type="button"
                    className={iconButton}
                    aria-label={`${t("Remove from queue")}: ${item.meta.name}`}
                    onClick={() => removeItem(item.id)}
                  >
                    <Trash2 size={17} aria-hidden="true" />
                  </button>
                </li>
              ))}
            </ol>
          )}

          {(confirmClear || (panel === "queue" && hasItems)) && (
            <footer
              key={confirmClear ? "confirm" : "play"}
              data-arrives=""
              className="border-t border-edge p-3"
            >
              {confirmClear ? (
                <div className="flex items-center gap-2">
                  <p className="min-w-0 flex-1 px-2 text-sm font-semibold">
                    {panel === "history" ? t("Clear this list?") : t("Clear your queue?")}
                  </p>
                  <button
                    type="button"
                    ref={(node) => node?.focus()}
                    onClick={() => setConfirmClear(false)}
                    className={`${footerButton} bg-raised hover:bg-elevated`}
                  >
                    {t("Cancel")}
                  </button>
                  <button
                    type="button"
                    onClick={clearAll}
                    className={`${footerButton} bg-red-600 text-white hover:bg-red-700`}
                  >
                    {t("Clear")}
                  </button>
                </div>
              ) : (
                <div className="flex">
                  <button
                    type="button"
                    onClick={() => {
                      if (startQueue({ resume: hasStartedQueue })) {
                        setOpen(false);
                      }
                    }}
                    className={`${footerButton} flex-1 bg-ink text-canvas hover:opacity-85`}
                  >
                    <Play size={16} fill="currentColor" aria-hidden="true" />
                    {hasStartedQueue ? t("Continue your queue") : t("Start your queue")}
                  </button>
                </div>
              )}
            </footer>
          )}
        </div>
      </dialog>
    </>,
    document.body,
  );
}
