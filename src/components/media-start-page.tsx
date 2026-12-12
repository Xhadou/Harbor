import { ArrowRight, CalendarRange, Globe2, Tv } from "lucide-react";
import type { Ref } from "react";
import { NavGlyph } from "@/components/icons/nav-glyph";
import { useT } from "@/lib/i18n";
import "./media-start-page.css";

/** Shared first-run composition; each view retains its existing setup flow. */
export function MediaStartPage({
  onSetup,
  actionLabel,
  actionRef,
}: {
  onSetup: () => void;
  actionLabel?: string;
  actionRef?: Ref<HTMLButtonElement>;
}) {
  const t = useT();
  const routes = [
    { Icon: Tv, title: t("M3U playlist"), text: t("start.live.playlist") },
    {
      Icon: Globe2,
      title: t("Xtream codes"),
      text: t("Server URL plus username and password."),
    },
    { Icon: CalendarRange, title: t("EPG / XMLTV only"), text: t("start.live.guide") },
  ];

  return (
    <section
      className="media-start-page"
      data-media-start="live"
      aria-labelledby="media-start-live-title"
    >
      <div className="media-start-inner">
        <header className="media-start-copy">
          <h1 className="font-display" id="media-start-live-title">
            <NavGlyph name="livetv" />
            {t("nav.live")}
          </h1>
          <p>{t("start.live.description")}</p>
          <button
            ref={actionRef}
            type="button"
            className="mac-btn mac-btn-lg mac-btn-main media-start-primary rounded-lg bg-ink text-canvas"
            onClick={onSetup}
          >
            {actionLabel ?? t("Connect a provider")}
            <ArrowRight size={19} className="dir-icon" aria-hidden="true" />
          </button>
        </header>
        <div className="media-start-paths">
          <h2>{t("start.ways")}</h2>
          <ul>
            {routes.map(({ Icon, title, text }) => (
              <li key={title}>
                <span className="media-start-route-icon">
                  <Icon size={22} strokeWidth={1.6} aria-hidden="true" />
                </span>
                <div>
                  <h3>{title}</h3>
                  <p>{text}</p>
                </div>
              </li>
            ))}
          </ul>
        </div>
      </div>
    </section>
  );
}
