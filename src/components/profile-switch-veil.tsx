import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { AvatarImage } from "@/components/avatar-image";
import { useCoverNativeChrome } from "@/chrome/mac/use-native-chrome-cover";
import { registerProfileSwitchVeil, type VeilProfile } from "@/lib/profile-switch-veil";

// Cover up, hold while the new profile's pages render underneath, zoom through.
const COVER_MS = 460;
const SETTLE_MS = 380;
const LIFT_MS = 640;

type Phase = "cover" | "hold" | "lift";

export function ProfileSwitchVeil() {
  const [run, setRun] = useState<{ profile: VeilProfile; phase: Phase } | null>(null);
  const timers = useRef<number[]>([]);
  useCoverNativeChrome("profile-switch", run != null && run.phase !== "lift");

  useEffect(() => {
    const clear = () => {
      timers.current.forEach((id) => window.clearTimeout(id));
      timers.current = [];
    };
    registerProfileSwitchVeil(({ profile, commit }) => {
      clear();
      setRun({ profile, phase: "cover" });
      const at = (ms: number, fn: () => void) => timers.current.push(window.setTimeout(fn, ms));
      at(COVER_MS, () => {
        commit();
        setRun({ profile, phase: "hold" });
      });
      at(COVER_MS + SETTLE_MS, () => setRun({ profile, phase: "lift" }));
      at(COVER_MS + SETTLE_MS + LIFT_MS, () => setRun(null));
    });
    return () => {
      registerProfileSwitchVeil(null);
      clear();
    };
  }, []);

  if (!run) return null;
  const { profile, phase } = run;
  return createPortal(
    <div
      aria-hidden
      data-profile-veil={phase}
      className="pointer-events-auto fixed inset-0 z-[190] flex flex-col items-center justify-center gap-5 bg-canvas"
    >
      <span
        data-profile-veil-avatar=""
        className="flex h-28 w-28 items-center justify-center overflow-hidden rounded-full bg-elevated"
        style={{ boxShadow: profile.color ? `0 0 0 3px ${profile.color}` : undefined }}
      >
        <AvatarImage src={profile.avatar} className="h-full w-full object-cover" />
      </span>
      <span data-profile-veil-name="" className="text-[17px] font-medium text-ink">
        {profile.name}
      </span>
    </div>,
    document.body,
  );
}
