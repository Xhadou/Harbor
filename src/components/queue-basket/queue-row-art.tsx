import { ListVideo, Play } from "lucide-react";
import { useState } from "react";
import type { QueueItem } from "@/lib/queue";

/** The still of the queued episode, or the title's wide art, with a press-to-play cover. */
export function QueueRowArt({
  item,
  label,
  onPlay,
}: {
  item: QueueItem;
  label: string;
  onPlay: () => void;
}) {
  const [failed, setFailed] = useState<readonly string[]>([]);
  const art = [item.episode?.still, item.meta.background, item.meta.poster].find(
    (url): url is string => !!url && !failed.includes(url),
  );

  return (
    <button type="button" className="queue-row-art" aria-label={label} onClick={onPlay}>
      {art ? (
        <img
          src={art}
          alt=""
          loading="lazy"
          draggable={false}
          onError={() => setFailed((list) => [...list, art])}
        />
      ) : (
        <ListVideo size={20} aria-hidden="true" />
      )}
      <span className="queue-row-art__play" aria-hidden="true">
        <Play size={18} fill="currentColor" />
      </span>
    </button>
  );
}
