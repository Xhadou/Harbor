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
  "h-11 rounded-full bg-white/15 px-6 text-[14px] font-bold text-white ring-1 ring-white/30 transition-colors hover:bg-white/25";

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
      className="fixed inset-0 z-[1000] flex flex-col items-center justify-center overflow-hidden bg-gradient-to-b from-[#3aa6c4] via-[#1c789f] to-[#0a3d5c] px-8 text-center text-white"
    >
      <Bubbles />
      <div className="curfew-bob pointer-events-none absolute bottom-[14%] left-[8%]">
        <img
          src="/kids/doodles/liloctored.png"
          alt=""
          draggable={false}
          className="h-24 w-auto opacity-80"
        />
      </div>
      <img
        src="/kids/doodles/lilpurpocto.png"
        alt=""
        draggable={false}
        className="pointer-events-none absolute bottom-[10%] right-[10%] h-20 w-auto opacity-70"
      />

      <HarborMark className="curfew-sail relative h-24 w-24" />
      <h1 className="relative mt-4 font-display text-[clamp(40px,7vw,72px)] font-bold leading-none tracking-tight drop-shadow-[0_3px_12px_rgba(0,0,0,0.35)]">
        {t("Time's up!")}
      </h1>
      <p className="relative mt-4 max-w-md text-[18px] font-medium leading-relaxed text-white/90">
        {t(
          "The ship is sailing away. Thanks for watching with Harbor, it's time to listen to your grown-ups.",
        )}
      </p>

      {!hash && (
        <p className="relative mt-8 text-[14px] text-white/80">
          {t("Ask a grown-up to switch profiles.")}
        </p>
      )}
      <div className="relative mt-9 flex flex-wrap items-center justify-center gap-3">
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

const BUBBLES = [
  { left: 8, size: 14 },
  { left: 22, size: 9 },
  { left: 38, size: 18 },
  { left: 56, size: 11 },
  { left: 70, size: 15 },
  { left: 84, size: 10 },
  { left: 93, size: 13 },
];

function Bubbles() {
  return (
    <div className="pointer-events-none absolute inset-0">
      {BUBBLES.map((b, i) => (
        <span
          key={i}
          className="curfew-bubble absolute bottom-0 rounded-full bg-white/25"
          style={{
            left: `${b.left}%`,
            width: `${b.size}px`,
            height: `${b.size}px`,
            animationDelay: `-${(1 + ((i * 1.7) % 6)).toFixed(1)}s`,
            animationDuration: `${6 + (i % 4)}s`,
          }}
        />
      ))}
    </div>
  );
}
