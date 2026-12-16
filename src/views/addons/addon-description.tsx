import { useGlideOpen } from "@/lib/glide-height";
import { ChevronDown } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { useT } from "@/lib/i18n";

export function AddonDescription({ text }: { text: string }) {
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
    <div className="max-w-2xl">
      <p
        ref={ref}
        className={`text-[14px] leading-relaxed text-ink-muted ${more.shown ? "" : "line-clamp-3"}`}
      >
        {text}
      </p>
      {showToggle && (
        <button
          type="button"
          onClick={() => more.toggle()}
          className="mt-2 inline-flex items-center gap-1 text-[11.5px] font-bold uppercase tracking-[0.18em] text-accent transition-opacity hover:opacity-80"
        >
          {more.open ? t("Show less") : t("View more")}
          <ChevronDown
            size={12}
            strokeWidth={2.6}
            className={`transition-transform duration-200 ${more.open ? "rotate-180" : ""}`}
          />
        </button>
      )}
    </div>
  );
}
