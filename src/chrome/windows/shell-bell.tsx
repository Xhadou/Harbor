import { useSyncExternalStore } from "react";
import { NotificationCenter } from "@/components/notification-center/notification-center";
import { useActiveKid } from "@/lib/profiles";
import { bellPlaceStore } from "./shell-bell-place";

/** Notifications on Windows, with the bell in the sidebar's foot. A kids profile has none. */
export function ShellBell() {
  const kid = useActiveKid();
  const foot = useSyncExternalStore(...bellPlaceStore);
  return kid ? null : <NotificationCenter foot={foot} />;
}
