import { useEffect, useState } from "react";
import { PIN_TRIED, pinWaitMs, type PinLock } from "@/lib/pin-guard";

/** Whole seconds until the PIN may be tried again, counting down; 0 when it may be now. */
export function usePinWait(lock: PinLock | null | undefined): number {
  const [, tick] = useState(0);
  const seconds = lock ? Math.ceil(pinWaitMs(lock) / 1000) : 0;
  const waiting = seconds > 0;
  useEffect(() => {
    const again = () => tick((n) => n + 1);
    window.addEventListener(PIN_TRIED, again);
    const timer = waiting ? window.setInterval(again, 500) : undefined;
    return () => {
      window.removeEventListener(PIN_TRIED, again);
      window.clearInterval(timer);
    };
  }, [waiting]);
  return seconds;
}
