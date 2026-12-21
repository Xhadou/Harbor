import type { ReactNode } from "react";
import { goBigPictureTab } from "@/lib/big-picture";
import { useParental } from "@/lib/parental";
import { useProfiles } from "@/lib/profiles";
import { BpWhoPin } from "./bp-who-is-watching-pin";

/** Settings on the big screen: behind the PIN while the profile's locks are on. */
export function BpSettingsGate({ children }: { children: ReactNode }) {
  const { locked, pinProved } = useParental();
  const { activeProfile } = useProfiles();
  if (!locked || !activeProfile) return children;
  return (
    <div className="flex h-full items-center justify-center">
      <BpWhoPin
        profile={activeProfile}
        onCancel={() => goBigPictureTab("home")}
        onSuccess={pinProved}
      />
    </div>
  );
}
