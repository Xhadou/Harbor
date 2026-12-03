import { useEffect, useState } from "react";
import { pushAvatarToEcosystem } from "@/lib/account/avatar-sync";
import { useProfiles } from "@/lib/profiles";
import { useSettings } from "@/lib/settings";
import { isNuvioProviderActive } from "@/lib/nuvio/nuvio-client";
import { currentAuthor, subscribeAuthor } from "@/lib/theme-auth";

export function HarborAvatarSync() {
  const { settings } = useSettings();
  const { activeProfile } = useProfiles();
  const [author, setAuthor] = useState(currentAuthor);

  useEffect(() => subscribeAuthor(() => setAuthor(currentAuthor())), []);

  const isNuvio = settings.accountProvider === "nuvio" || isNuvioProviderActive();
  const value = isNuvio
    ? (activeProfile?.avatar ?? null)
    : (activeProfile?.avatar ?? settings.harborAvatar ?? null);

  useEffect(() => {
    // The account's picture follows the primary profile only.
    if (!author || isNuvio) return;
    if (activeProfile?.isPrimary === false) return;
    void pushAvatarToEcosystem(value);
  }, [author?.id, value, isNuvio]);

  return null;
}
