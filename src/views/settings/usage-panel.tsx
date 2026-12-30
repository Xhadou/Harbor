import { useEffect, useState } from "react";
import { SoftSwap } from "@/components/soft-swap";
import { activeScopedProfileId } from "@/lib/active-profile-id";
import { useT, useUiLanguage } from "@/lib/i18n";
import { useActiveKid } from "@/lib/profiles";
import {
  dayOf,
  sumOf,
  titlesOf,
  USAGE_KINDS,
  USAGE_PERIODS,
  type TitleUse,
  type UsageKind,
  type UsagePeriod,
} from "@/lib/usage/book";
import { refreshUsage, resetUsage, useUsageBook } from "@/lib/usage/desk";
import { apart, formatDay, useSize } from "@/lib/usage/size";
import {
  OptionScale,
  ModalButton,
  ROW_ACTION,
  ROW_ACTION_DANGER,
  ROW_DESC,
  SettingsModal,
} from "./kit";
import { Section } from "./shared";
import { Ring, SHADES, Swatch } from "./storage/ring";

const KINDS: Record<UsageKind, { label: string; shade: string }> = {
  film: { label: "Films and episodes", shade: SHADES.film },
  download: { label: "Downloads", shade: SHADES.downloads },
  trailer: { label: "Trailers", shade: SHADES.trailer },
  live: { label: "Live TV", shade: SHADES.live },
  other: { label: "Pictures and lists", shade: SHADES.other },
};

const PERIODS: Record<UsagePeriod, string> = {
  today: "Today",
  month: "This month",
  all: "All time",
};

const REFRESH_MS = 5000;
const TITLES = 20;

/** A child's profile is led elsewhere; until then it is shown nothing. */
export function UsagePanel() {
  return useActiveKid() ? null : <Usage />;
}

function Usage() {
  const t = useT();
  const size = useSize();
  const language = useUiLanguage();
  const book = useUsageBook();
  const [period, setPeriod] = useState<UsagePeriod>("month");
  const [asking, setAsking] = useState(false);

  useEffect(() => {
    void refreshUsage();
    const again = window.setInterval(() => void refreshUsage(), REFRESH_MS);
    return () => window.clearInterval(again);
  }, []);

  const today = dayOf(new Date());
  const sum = book ? sumOf(book, period, today) : null;
  const titles = book ? titlesOf(book, period, today, activeScopedProfileId()) : [];
  const empty = sum !== null && sum.total === 0;

  return (
    <div className="harbor-cascade flex flex-col gap-10">
      <div className="hset-overview-frame flex flex-col gap-6">
        <div className="self-center">
          <OptionScale
            value={period}
            options={USAGE_PERIODS}
            onChange={setPeriod}
            format={(id) => t(PERIODS[id])}
          />
        </div>
        <div className="hset-overview">
          <Ring
            parts={USAGE_KINDS.map((kind) => ({
              id: kind,
              label: t(KINDS[kind].label),
              shade: KINDS[kind].shade,
              bytes: sum?.kinds[kind] ?? 0,
            }))}
            name={t("Data usage")}
            total={sum ? size(sum.total) : ""}
            size={size}
            under={empty ? t("Nothing counted yet") : undefined}
          />
          <div className="hset-panel">
            {USAGE_KINDS.map((kind) => (
              <div key={kind} className="hset-part">
                <Swatch shade={KINDS[kind].shade} />
                <span className="min-w-0">{t(KINDS[kind].label)}</span>
                <span className="hset-part-size hset-swap">
                  <SoftSwap swapKey={size(sum?.kinds[kind] ?? 0)}>
                    {sum ? size(sum.kinds[kind] ?? 0) : ""}
                  </SoftSwap>
                </span>
              </div>
            ))}
            {sum !== null && sum.sent > 0 && (
              <div className="hset-part">
                <span aria-hidden className="w-[11px] shrink-0" />
                <span className="text-ink-subtle">
                  {t("{size} sent to other peers", { size: size(sum.sent) })}
                </span>
              </div>
            )}
          </div>
        </div>
      </div>

      {titles.length > 0 && (
        <Section title={t("What used the most")}>
          <SoftSwap swapKey={period} className="hset-list">
            {titles.slice(0, TITLES).map((title) => (
              <TitleLine key={title.id} title={title} />
            ))}
          </SoftSwap>
        </Section>
      )}

      <div className="flex flex-wrap items-center gap-x-6 gap-y-3">
        <div className={`flex min-w-0 flex-1 basis-[320px] flex-col gap-1 ${ROW_DESC}`}>
          {book && <p>{t("Counting since {date}", { date: formatDay(book.since, language) })}</p>}
          <p>{t("Your home network and this device don't count.")}</p>
          <p>
            {t(
              "Some pictures, and films converted for another screen, don't say how big they are. They are missing here.",
            )}
          </p>
        </div>
        <button
          type="button"
          disabled={!book || book.lines.length === 0}
          onClick={() => setAsking(true)}
          className={`${ROW_ACTION} hset-ready`}
        >
          {t("Reset")}
        </button>
      </div>

      <SettingsModal
        open={asking}
        onClose={() => setAsking(false)}
        title={t("Reset data usage?")}
        width={460}
        actions={
          <>
            <ModalButton ghost onClick={() => setAsking(false)}>
              {t("Cancel")}
            </ModalButton>
            <button
              type="button"
              onClick={() => {
                setAsking(false);
                void resetUsage().catch(() => {});
              }}
              className={ROW_ACTION_DANGER}
            >
              {t("Reset")}
            </button>
          </>
        }
      >
        <p className={ROW_DESC}>{t("All numbers start again from zero.")}</p>
      </SettingsModal>
    </div>
  );
}

function TitleLine({ title }: { title: TitleUse }) {
  const t = useT();
  const size = useSize();
  const under = [
    title.quality ?? "",
    title.perHour === null ? "" : t("{size} an hour", { size: size(title.perHour) }),
  ]
    .filter(Boolean)
    .map(apart)
    .join(" · ");
  return (
    <div className="hset-title-row">
      {title.poster ? (
        <img src={title.poster} alt="" loading="lazy" className="hset-title-poster" />
      ) : (
        <span aria-hidden className="hset-title-poster" />
      )}
      <span className="flex min-w-0 flex-1 flex-col items-start gap-0.5">
        <span className="max-w-full truncate text-[16.5px] font-medium text-ink" dir="auto">
          {title.name}
        </span>
        {under && (
          <span className="max-w-full truncate text-[14.5px] text-ink-subtle">{under}</span>
        )}
      </span>
      <span className="hset-part-size">{size(title.total)}</span>
    </div>
  );
}
