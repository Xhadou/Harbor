import { useState } from "react";
import { useT } from "@/lib/i18n";
import { type Profile } from "@/lib/profiles";
import { ownPin } from "@/lib/pin-guard";
import { verifyProfilePassword } from "@/lib/profile-password";
import { PinEntry } from "./pin-entry";
import { PinFace } from "./pin-face";

export function PasswordPrompt({
  profile,
  onSuccess,
  onCancel,
}: {
  profile: Profile;
  onSuccess: () => void;
  onCancel: () => void;
}) {
  const t = useT();
  // A forgotten PIN is off before the prompt has gone.
  const [targetHash] = useState(profile.passwordHash);
  if (!targetHash) return null;
  return (
    <PinEntry
      size="page"
      escapes
      face={<PinFace color={profile.color} avatar={profile.avatar} />}
      title={t("Enter {name}'s PIN", { name: profile.name })}
      subtitle={t("Profile is locked. Enter the 4-digit PIN to continue.")}
      mode="verify"
      verify={(pin) => verifyProfilePassword(pin, targetHash)}
      lock={ownPin(profile.id)}
      onComplete={onSuccess}
      onBack={onCancel}
    />
  );
}
