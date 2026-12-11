import { useEffect } from "react";
import { useSettings } from "@/lib/settings";
import { useView } from "@/lib/view";

const STYLE_ID = "harbor-custom-css";
const OVERLAY_ID = "harbor-custom-overlay";

function runCustomCleanup() {
  const w = window as unknown as Record<string, unknown>;
  const fn = w.__harborCustomCleanup;
  if (typeof fn === "function") {
    try {
      (fn as () => void)();
    } catch {
      void 0;
    }
  }
  w.__harborCustomCleanup = undefined;
}

export function CustomCodeMount() {
  const { settings } = useSettings();
  const { player } = useView();

  useEffect(() => {
    if (typeof document === "undefined") return;
    let el = document.getElementById(STYLE_ID) as HTMLStyleElement | null;
    if (!el) {
      el = document.createElement("style");
      el.id = STYLE_ID;
      document.head.appendChild(el);
    }
    el.textContent = settings.customCss ?? "";
    return () => {
      if (el && !settings.customCss) el.textContent = "";
    };
  }, [settings.customCss]);

  useEffect(() => {
    if (typeof window === "undefined") return;
    const code = (settings.customJs ?? "").trim();
    if (!code) return;
    try {
      new Function(code)();
    } catch (err) {
      console.warn("[harbor-custom-js] error:", err);
    }
    return () => runCustomCleanup();
  }, [settings.customJs]);

  return (
    <div
      id={OVERLAY_ID}
      aria-hidden
      className={`pointer-events-none fixed inset-0 z-[100] ${player ? "hidden" : ""}`}
      dangerouslySetInnerHTML={{ __html: settings.customHtml ?? "" }}
    />
  );
}
