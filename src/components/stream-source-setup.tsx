import { Check, Loader2 } from "lucide-react";
import { useId, useState, type ReactNode } from "react";
import { AddonLogo } from "@/components/addon-logo";
import { SourceOffers, useSourceOffers } from "@/components/source-offers";
import { installFromUrl } from "@/lib/addon-store";
import type { Addon } from "@/lib/addons";
import { useT } from "@/lib/i18n";
import { declaresStream } from "@/lib/streams/addon-priority";

/**
 * What a streaming source is, the ones already there, and the ways to add one.
 * Setup shows it as a step; the first Play without a source shows it as a
 * dialog, so both say the same thing.
 */
export function StreamSourceSetup({
  titleId,
  sources,
  playing,
  onBrowse,
  dialog = false,
  footer,
}: {
  titleId: string;
  /** Enabled addons that find streams; null while they are still being read. */
  sources: Addon[] | null;
  /** The title Play was pressed on, when that is what brought this up. */
  playing?: string;
  onBrowse: () => void;
  /** In a dialog it takes the dialog's sizes: a heading, not a page title. */
  dialog?: boolean;
  /** The host's own button, set at the end of the row that holds "Browse addons". */
  footer?: ReactNode;
}) {
  const t = useT();
  const fieldId = useId();
  const [link, setLink] = useState("");
  /** The address being added: the field's, or one of the offers'. */
  const [adding, setAdding] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [note, setNote] = useState<string | null>(null);
  const found = sources !== null && sources.length > 0;
  const offers = useSourceOffers(sources !== null && !found);
  const busy = adding !== null;
  const typed = link.trim();
  const large = dialog ? "" : "mac-btn-lg";

  const add = async (address: string) => {
    if (!address || busy) return;
    setAdding(address);
    setError(null);
    setNote(null);
    try {
      const { addon } = await installFromUrl(address);
      window.dispatchEvent(
        new CustomEvent("harbor:addons-changed", {
          detail: { id: addon.manifest.id, installed: true },
        }),
      );
      setLink("");
      if (!declaresStream(addon)) {
        setNote(
          t("{name} was added, but it does not find streams. Add one that does.", {
            name: addon.manifest.name,
          }),
        );
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : t("Install failed."));
    } finally {
      setAdding(null);
    }
  };

  return (
    <div className={`flex flex-col ${dialog ? "gap-4" : "gap-5"}`}>
      <div className="flex flex-col gap-1.5">
        <h1
          id={titleId}
          tabIndex={-1}
          className={`${dialog ? "mac-type-heading" : "mac-type-title"} text-ink outline-none`}
        >
          {found ? t("Streaming sources") : t("Add a streaming source")}
        </h1>
        <p className={`${dialog ? "mac-type-body" : "mac-type-lead"} text-ink-muted`}>
          {t(
            "Harbor lists films and shows, but it does not hold the video. A streaming source is an addon that finds it.",
          )}{" "}
          {found
            ? t("These are ready:")
            : playing
              ? t("You need one to play {title}.", { title: playing })
              : t("You need one to play anything.")}
        </p>
      </div>

      {sources === null ? (
        <p className="mac-type-body flex items-center gap-2 text-ink-subtle">
          <Loader2 size={14} className="animate-spin" />
          {t("Looking for your addons…")}
        </p>
      ) : found ? (
        <ul className="mac-setup-list">
          {sources.map((a) => (
            <li key={a.transportUrl}>
              <AddonLogo
                addonId={a.manifest.id}
                addonName={a.manifest.name}
                manifestLogo={a.manifest.logo}
              />
              <span className="min-w-0 flex-1 truncate">{a.manifest.name}</span>
              <Check size={15} strokeWidth={2.4} className="shrink-0 text-accent" />
            </li>
          ))}
        </ul>
      ) : (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void add(typed);
          }}
          className="flex flex-col gap-2.5"
        >
          {/* It closes over the form's gap while it is empty. */}
          <div className="-mb-2.5">
            <SourceOffers offers={offers} adding={adding} onAdd={(url) => void add(url)} />
          </div>
          <label htmlFor={fieldId} className="mac-label">
            {offers.length > 0 ? t("Or paste an addon's link") : t("Addon link")}
          </label>
          <div className="flex items-center gap-2">
            <input
              id={fieldId}
              type="text"
              value={link}
              // Read-only, not disabled, while it works: a disabled field drops focus.
              readOnly={busy}
              onChange={(e) => setLink(e.target.value)}
              placeholder="https://…/manifest.json"
              spellCheck={false}
              autoComplete="off"
              className={`mac-field ${dialog ? "" : "mac-field-lg"} min-w-0 flex-1 font-mono outline-none`}
            />
            <button
              type="submit"
              disabled={busy || !typed}
              className={`mac-btn ${large} mac-btn-main flex shrink-0`}
            >
              {busy && adding === typed ? t("Adding…") : t("Add")}
            </button>
          </div>
          {error && <p className="mac-type-small text-danger">{error}</p>}
          {note && <p className="mac-type-small text-ink-muted">{note}</p>}
          <p className="mac-type-small text-ink-subtle">
            {t("Paste the link from an addon's page; a stremio:// link works too.")}
          </p>
        </form>
      )}
      {(footer || (sources !== null && !found)) && (
        <div className="flex items-center justify-between gap-2">
          {sources !== null && !found ? (
            <button
              type="button"
              onClick={onBrowse}
              className={`mac-btn ${large} mac-btn-secondary flex`}
            >
              {t("Browse addons")}
            </button>
          ) : (
            <span />
          )}
          {footer}
        </div>
      )}
      {!dialog && (
        <p className="mac-type-small text-ink-subtle">
          {t("Coming from Stremio? Bring your library and addons in from Settings.")}
        </p>
      )}
    </div>
  );
}
