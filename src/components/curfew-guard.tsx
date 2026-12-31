import { SoftDiv } from "@/components/soft-swap";
import { useCoverNativeChrome } from "@/chrome/mac/use-native-chrome-cover";
import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { HarborMark } from "@/components/icons/harbor-mark";
import { ParentalPinModal } from "@/components/parental-pin-modal";
import { useBigPicture } from "@/lib/big-picture";
import { loadCurfew, saveCurfew, type CurfewRecord } from "@/lib/curfew";
import { useT } from "@/lib/i18n";
import { parentPin } from "@/lib/pin-guard";
import { verifyProfilePassword } from "@/lib/profile-password";
import { useProfiles, type Profile } from "@/lib/profiles";
import { useView } from "@/lib/view";

export function CurfewGuard() {
  const { activeProfile, openPicker, pickerOpen } = useProfiles();
  const bigPicture = useBigPicture().active;
  const { player, exitPlayer } = useView();
  const profileId = activeProfile?.id ?? null;
  const limit = activeProfile?.kid?.curfewMinutes ?? null;

  const [rec, setRec] = useState<CurfewRecord>(() =>
    profileId ? loadCurfew(profileId) : { date: "", seconds: 0, unlocked: false },
  );

  useEffect(() => {
    if (profileId) setRec(loadCurfew(profileId));
  }, [profileId]);

  const locked = !!limit && !rec.unlocked && rec.seconds >= limit * 60;

  useEffect(() => {
    if (!profileId || !limit || locked || !player) return;
    const id = window.setInterval(() => {
      setRec((r) => {
        const next = { ...r, seconds: r.seconds + 1 };
        saveCurfew(profileId, next);
        return next;
      });
    }, 1000);
    return () => window.clearInterval(id);
  }, [profileId, limit, locked, player]);

  useEffect(() => {
    if (locked && player) exitPlayer();
  }, [locked, player, exitPlayer]);

  if (!locked || !profileId || !activeProfile) return null;
  // Switching profile: the picker covers the window itself, and this is back if nobody is picked.
  if (pickerOpen && !bigPicture) return null;

  return (
    <CurfewLockdown
      profile={activeProfile}
      onUnlock={() => {
        const next = { ...rec, unlocked: true };
        saveCurfew(profileId, next);
        setRec(next);
      }}
      onSwitch={() => openPicker({ kind: "list" })}
    />
  );
}

const WAY_ON =
  "h-11 rounded-full bg-ink/[0.09] px-6 text-[15px] font-semibold text-ink transition-colors duration-200 hover:bg-ink/[0.15]";

function CurfewLockdown({
  profile,
  onUnlock,
  onSwitch,
}: {
  profile: Profile;
  onUnlock: () => void;
  onSwitch: () => void;
}) {
  const t = useT();
  useCoverNativeChrome("curfew", true);
  const hash = profile.kid?.parentPinHash ?? null;
  const [asking, setAsking] = useState(false);

  return createPortal(
    // z-[1000], above the Big Picture portal at z-[900]. A curfew lockout is the one
    // surface in the app that must be topmost on every entry: at z-[300] it painted
    // UNDERNEATH Big Picture, so on the television shell it would have been mounted,
    // running and completely invisible, which is the appearance of child safety without
    // any of it.
    <SoftDiv
      data-arrives=""
      className="fixed inset-0 z-[1000] flex flex-col items-center justify-center overflow-hidden bg-canvas px-8 text-center"
    >
      <HarborMark large className="picker-rise h-14 w-14" />
      <h1
        className="picker-rise mt-6 font-display text-[44px] font-semibold leading-none tracking-tight text-ink"
        style={{ animationDelay: "90ms" }}
      >
        {t("Time's up!")}
      </h1>
      <p
        className="picker-rise mt-4 max-w-md text-[16px] leading-relaxed text-ink-muted"
        style={{ animationDelay: "160ms" }}
      >
        {t(
          "The ship is sailing away. Thanks for watching with Loaf, it's time to listen to your grown-ups.",
        )}
      </p>

      {!hash && (
        <p
          className="picker-rise mt-6 text-[14px] text-ink-subtle"
          style={{ animationDelay: "230ms" }}
        >
          {t("Ask a grown-up to switch profiles.")}
        </p>
      )}
      <div
        className="picker-rise mt-9 flex flex-wrap items-center justify-center gap-3"
        style={{ animationDelay: "230ms" }}
      >
        {hash && (
          <button type="button" autoFocus onClick={() => setAsking(true)} className={WAY_ON}>
            {t("Keep watching")}
          </button>
        )}
        <button type="button" onClick={onSwitch} className={WAY_ON}>
          {t("Switch profile")}
        </button>
      </div>
      {hash && asking && (
        <ParentalPinModal
          mode={{ kind: "unlock", onUnlock, onCancel: () => setAsking(false) }}
          verify={(pin) => verifyProfilePassword(pin, hash)}
          lock={parentPin(profile.id)}
          parent
          above
        />
      )}
    </SoftDiv>,
    document.body,
  );
}
