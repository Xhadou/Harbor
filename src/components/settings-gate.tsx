import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { NAV_ITEMS } from "@/chrome/nav-items";
import { ParentalPinModal } from "@/components/parental-pin-modal";
import { useParental } from "@/lib/parental";
import { useProfiles } from "@/lib/profiles";
import { holdSettings } from "@/lib/settings-gate";
import { useView } from "@/lib/view";

/** Asks for the PIN in front of Settings, and takes a profile that comes on off a locked page. */
export function SettingsGate() {
  const { locked, hiddenTabs, unlock, pinLock } = useParental();
  const { activeId } = useProfiles();
  const { view, setView } = useView();
  const [open, setOpen] = useState<(() => void) | null>(null);

  useLayoutEffect(
    () => (locked ? holdSettings((next) => setOpen(() => next)) : undefined),
    [locked],
  );

  const now = useRef({ locked, hiddenTabs, view, setView });
  now.current = { locked, hiddenTabs, view, setView };
  // Only on a change of profile: locks set from Settings must not close it under the person.
  useEffect(() => {
    setOpen(null);
    const { locked, hiddenTabs, view, setView } = now.current;
    if (!locked) return;
    const tab = NAV_ITEMS.find((item) => item.view === view)?.parentalKey;
    if (view === "settings" || (tab && hiddenTabs[tab])) setView("home");
  }, [activeId]);

  if (!open) return null;
  return (
    <ParentalPinModal
      mode={{
        kind: "unlock",
        onUnlock: () => {
          setOpen(null);
          open();
        },
        onCancel: () => setOpen(null),
      }}
      verify={unlock}
      lock={pinLock}
    />
  );
}
