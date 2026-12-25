import { useT } from "@/lib/i18n";
import { settleEditionNotice } from "@/lib/updater/edition-notice";
import { useView } from "@/lib/view";
import { Ghost, Primary, Row } from "./update-card";

/** `settingsAnchor("Edition")`, without bringing Settings into what Harbor starts with. */
const EDITION_ANCHOR = "set-edition";

/** Tells someone who has the React edition, once, that there is a Swift one. */
export function EditionCard() {
  const t = useT();
  const { openSettings } = useView();
  return (
    <div className="w-[372px] max-w-[calc(100vw-2.5rem-2px)]">
      <div className="harbor-update-sky relative h-[132px]">
        <div
          aria-hidden
          className="harbor-update-sun absolute start-[calc(50%-11px)] top-[84px] h-[22px] w-[22px] rounded-full"
        />
      </div>
      <div className="flex flex-col gap-3 p-[18px] pt-3.5">
        <div>
          <div className="text-[15px] font-semibold text-ink">{t("Harbor has a new Mac app")}</div>
          <p className="mt-1 text-[13px] leading-snug text-ink-muted">
            {t("Made for the Mac: lighter and quicker.")}{" "}
            {t("You can switch back whenever you like.")}
          </p>
        </div>
        <Row>
          <Ghost onClick={settleEditionNotice}>{t("Not now")}</Ghost>
          <Primary
            fill="bg-ink"
            onClick={() => {
              settleEditionNotice();
              openSettings("updates", EDITION_ANCHOR);
            }}
          >
            {t("Try it")}
          </Primary>
        </Row>
      </div>
    </div>
  );
}
