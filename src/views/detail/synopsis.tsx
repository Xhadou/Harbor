import { useGlideOpen } from "@/lib/glide-height";
import { ChevronDown } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { useT } from "@/lib/i18n";

export function Synopsis({ text }: { text: string }) {
  const t = useT();
  const [showToggle, setShowToggle] = useState(false);
  const ref = useRef<HTMLParagraphElement>(null);
  const more = useGlideOpen(ref);

  useEffect(() => {
    more.reset();
    setShowToggle(false);
  }, [text]);

  useEffect(() => {
    if (more.shown) return;
    const el = ref.current;
    if (!el) return;
    const check = () => {
      if (el.scrollHeight > el.clientHeight + 1) setShowToggle(true);
    };
    check();
    const ro = new ResizeObserver(check);
    ro.observe(el);
    return () => ro.disconnect();
  }, [text, more.shown]);

  return (
    <div className="max-w-3xl">
      <p
        ref={ref}
        data-tauri-drag-region="false"
        className={`text-[16px] leading-relaxed text-ink-muted ${more.shown ? "" : "line-clamp-4"}`}
      >
        {text}
      </p>
      {showToggle && (
        <button
          type="button"
          onClick={() => more.toggle()}
          className="mt-3 inline-flex items-center gap-1 text-[13px] font-medium text-ink-muted transition-colors hover:text-ink"
        >
          {more.open ? t("Show less") : t("Show more")}
          <ChevronDown
            className={`h-3.5 w-3.5 transition-transform duration-200 ${more.open ? "rotate-180" : ""}`}
          />
        </button>
      )}
    </div>
  );
}
