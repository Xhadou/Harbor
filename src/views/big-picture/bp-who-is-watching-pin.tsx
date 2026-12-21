import { ChevronLeft, Delete } from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useForgotPin } from "@/hooks/use-forgot-pin";
import { usePinWait } from "@/hooks/use-pin-wait";
import { guardPin, ownPin } from "@/lib/pin-guard";
import { verifyProfilePassword } from "@/lib/profile-password";
import { verifyNuvioPin } from "@/lib/nuvio/nuvio-profiles";
import { profileInitials, type Profile } from "@/lib/profiles";
import { BpForgotPin } from "./bp-forgot-pin";
import { useBpT } from "./bp-i18n";
import { setBpFocus } from "./use-bp-focus";
import { bpWhoPrefersReducedMotion } from "./bp-who-is-watching-logic";

const PIN_LENGTH = 4;

const KEY_CLASS =
  "grid place-items-center rounded-[var(--bp-r-md)] border border-[var(--bp-edge)] bg-[var(--bp-panel)] font-semibold text-ink outline-none";

export function BpWhoPin({
  profile,
  onCancel,
  onSuccess,
}: {
  profile: Profile;
  onCancel: () => void;
  onSuccess: () => void;
}) {
  const t = useBpT();
  // A forgotten PIN is off before the pad has gone.
  const [hash] = useState(profile.passwordHash ?? "");
  const ref = useRef<HTMLDivElement | null>(null);
  const [reduce] = useState(bpWhoPrefersReducedMotion);
  const [pin, setPin] = useState("");
  const [busy, setBusy] = useState(false);
  const [shake, setShake] = useState(false);
  const [blink, setBlink] = useState(false);
  const secondsLeft = usePinWait(ownPin(profile.id));
  const cooling = secondsLeft > 0;
  const lock = useMemo(() => ownPin(profile.id), [profile.id]);
  const forgot = useForgotPin(lock);
  const [forgetting, setForgetting] = useState(false);
  const stopForgetting = useCallback(() => setForgetting(false), []);

  // The route-level seed pass is keyed on the shell's routeKey and this view
  // opens inside the layer that is already up, so it has to seed itself.
  useEffect(() => {
    if (forgetting) return;
    const id = window.setTimeout(() => {
      const first = ref.current?.querySelector<HTMLElement>(
        "[data-bp-focusable]:not([data-bp-disabled='true'])",
      );
      if (first) setBpFocus(first, { silent: true });
    }, 30);
    return () => window.clearTimeout(id);
  }, [cooling, forgetting]);

  const reject = useCallback(() => {
    if (reduce) {
      setBlink(true);
      window.setTimeout(() => setBlink(false), 140);
      return;
    }
    setShake(true);
    window.setTimeout(() => setShake(false), 400);
  }, [reduce]);

  const check = useCallback(
    async (candidate: string) => {
      setBusy(true);
      const ok = await guardPin(ownPin(profile.id), async () => {
        if (!profile.id.startsWith("nuvio-")) return verifyProfilePassword(candidate, hash);
        const slot = parseInt(profile.id.replace("nuvio-", ""), 10);
        return (await verifyNuvioPin(slot, candidate)).unlocked;
      });
      setBusy(false);
      if (ok) {
        onSuccess();
        return;
      }
      setPin("");
      reject();
    },
    [hash, onSuccess, profile.id, reject],
  );

  const press = useCallback(
    (digit: string) => {
      if (busy || cooling) return;
      const next = `${pin}${digit}`.slice(0, PIN_LENGTH);
      setPin(next);
      if (next.length === PIN_LENGTH) void check(next);
    },
    [busy, check, cooling, pin],
  );

  if (!hash) return null;

  if (forgetting && forgot)
    return (
      <BpForgotPin
        forgot={forgot}
        onBack={stopForgetting}
        onProved={() => {
          forgot.takeOff();
          onSuccess();
        }}
      />
    );

  const digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9"];

  return (
    <div
      ref={ref}
      data-bp-who-shake={shake ? "true" : undefined}
      style={{ opacity: blink ? 0.35 : 1 }}
      className="flex flex-col items-center gap-[clamp(16px,2.2vh,34px)]"
    >
      <span
        className="grid place-items-center overflow-hidden rounded-full"
        style={{
          height: "clamp(74px, 8vh, 124px)",
          width: "clamp(74px, 8vh, 124px)",
          background: profile.color,
          boxShadow: `0 0 0 2px color-mix(in oklab, ${profile.color} 62%, transparent)`,
        }}
      >
        {profile.avatar ? (
          <img
            src={profile.avatar}
            alt=""
            draggable={false}
            className="h-full w-full object-cover"
          />
        ) : (
          <span
            aria-hidden
            className="font-display font-semibold text-[var(--color-canvas)]"
            style={{ fontSize: "clamp(26px, 3vh, 44px)", lineHeight: 1 }}
          >
            {profileInitials(profile.name)}
          </span>
        )}
      </span>

      <div className="flex flex-col items-center gap-[clamp(6px,0.9vh,13px)]">
        <h2
          className="font-display text-ink"
          style={{ fontSize: "clamp(19px, 2.6vh, 38px)", fontWeight: 500, lineHeight: 1.1 }}
        >
          {t("Enter {name}'s PIN", { name: profile.name })}
        </h2>
        <p className="text-ink-muted" style={{ fontSize: "clamp(13px, 1.7vh, 22px)" }}>
          {cooling
            ? t("Too many tries. Try again in {seconds}s.", { seconds: secondsLeft })
            : t("Profile is locked. Enter the 4-digit PIN to continue.")}
        </p>
      </div>

      <div dir="ltr" className="flex items-center gap-[clamp(10px,1.2vh,18px)]" aria-hidden>
        {Array.from({ length: PIN_LENGTH }, (_, i) => (
          <span
            key={i}
            className="rounded-full"
            style={{
              height: "clamp(13px, 1.5vh, 21px)",
              width: "clamp(13px, 1.5vh, 21px)",
              background: i < pin.length ? "var(--bp-touch)" : "var(--bp-edge-2)",
            }}
          />
        ))}
      </div>

      <div
        dir="ltr"
        data-bp-grid
        className="grid grid-cols-3 gap-[clamp(10px,1.3vh,20px)]"
        style={{ gridAutoRows: "clamp(56px, 6vh, 84px)" }}
      >
        {digits.map((d) => (
          <button
            key={d}
            type="button"
            data-bp-focusable
            data-bp-key
            data-bp-disabled={cooling ? "true" : undefined}
            disabled={cooling}
            onClick={() => press(d)}
            className={KEY_CLASS}
            style={{ width: "clamp(56px, 6vh, 84px)", fontSize: "clamp(20px, 2.6vh, 36px)" }}
          >
            {d}
          </button>
        ))}
        <button
          type="button"
          data-bp-focusable
          data-bp-key
          data-bp-disabled={cooling ? "true" : undefined}
          disabled={cooling}
          aria-label={t("Delete")}
          onClick={() => setPin((p) => p.slice(0, -1))}
          className={KEY_CLASS}
          style={{ width: "clamp(56px, 6vh, 84px)" }}
        >
          <Delete size="42%" strokeWidth={2.2} />
        </button>
        <button
          type="button"
          data-bp-focusable
          data-bp-key
          data-bp-disabled={cooling ? "true" : undefined}
          disabled={cooling}
          onClick={() => press("0")}
          className={KEY_CLASS}
          style={{ width: "clamp(56px, 6vh, 84px)", fontSize: "clamp(20px, 2.6vh, 36px)" }}
        >
          0
        </button>
        <button
          type="button"
          data-bp-focusable
          data-bp-key
          aria-label={t("common.back")}
          onClick={onCancel}
          className={KEY_CLASS}
          style={{ width: "clamp(56px, 6vh, 84px)" }}
        >
          <ChevronLeft size="46%" strokeWidth={2.2} />
        </button>
      </div>

      {forgot && (
        <button
          type="button"
          data-bp-focusable
          data-bp-chip
          onClick={() => {
            setPin("");
            setForgetting(true);
          }}
          className="rounded-[var(--bp-r-md)] px-[clamp(16px,1.6vw,30px)] py-[clamp(8px,1.1vh,16px)] font-semibold text-ink-muted outline-none"
          style={{ fontSize: "clamp(13px, 1.8vh, 24px)" }}
        >
          {t("Forgot PIN?")}
        </button>
      )}
    </div>
  );
}
