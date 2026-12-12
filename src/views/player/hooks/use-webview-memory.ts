import { useEffect } from "react";
import { runMaintenance } from "@/lib/maintenance";

export function useWebviewMemory(active: boolean) {
  useEffect(() => {
    if (!active) return;
    return () => runMaintenance(true);
  }, [active]);
}
