import { useSettings } from "@/lib/settings";

export function useHarborLogo(): { mark: string | null; wordmark: string | null } {
  const { settings } = useSettings();
  return {
    mark: settings.customLogoMark || null,
    wordmark: settings.customLogoWordmark || null,
  };
}
