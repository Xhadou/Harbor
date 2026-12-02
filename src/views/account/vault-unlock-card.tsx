import { KeyRound } from "lucide-react";
import { useEffect, useState } from "react";
import { loginIdentity } from "@/lib/account/identity";
import { accountErrorMessage, type AccountErrorMessage } from "@/lib/account/error-messages";
import { hasVaultKey, onVaultKeyChanged } from "@/lib/profile-sync/vault-crypto";
import type { Author } from "@/lib/theme-auth";
import { useT } from "@/lib/i18n";
import { SettingRow } from "@/views/settings/kit";
import { SButton } from "@/views/settings/ui";
import { PasswordField } from "./fields";

/**
 * A device signed in before the vault existed has never been given the password the
 * vault key comes from, so it cannot bring its sign-ins to the user's other devices.
 * Asking once fixes that; signing in again checks the password before a key is made.
 */
export function VaultUnlockCard({ author }: { author: Author }) {
  const t = useT();
  const [hasKey, setHasKey] = useState(() => hasVaultKey(author.id));
  const [open, setOpen] = useState(false);
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AccountErrorMessage | null>(null);

  useEffect(() => {
    setHasKey(hasVaultKey(author.id));
    return onVaultKeyChanged(() => setHasKey(hasVaultKey(author.id)));
  }, [author.id]);

  if (hasKey) return null;

  const submit = async () => {
    if (!password || busy) return;
    setBusy(true);
    setError(null);
    try {
      await loginIdentity(author.username, password);
      setPassword("");
      setOpen(false);
    } catch (err) {
      setError(accountErrorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <SettingRow
        label={t("Bring your sign-ins to your other devices")}
        desc={t(
          "Enter your Harbor password once on this device. Your Stremio sign-ins and keys are locked with it before they leave, so Harbor's server can't read them.",
        )}
        icon={<KeyRound className="h-[18px] w-[18px]" />}
      >
        {!open && <SButton onClick={() => setOpen(true)}>{t("Enter password")}</SButton>}
      </SettingRow>
      {open && (
        <div className="flex flex-col gap-3 px-1 pb-2">
          <PasswordField
            label={t("Harbor password")}
            value={password}
            onChange={setPassword}
            onEnter={() => void submit()}
          />
          {error && (
            <p
              role="alert"
              className="rounded-md bg-danger/10 px-3.5 py-2.5 text-[14px] leading-snug text-danger"
            >
              {error.kind === "built-in" ? t(error.key) : error.detail}
            </p>
          )}
          <div className="flex gap-2">
            <SButton variant="primary" onClick={() => void submit()} disabled={!password || busy}>
              {t("Confirm")}
            </SButton>
            <SButton onClick={() => setOpen(false)}>{t("Cancel")}</SButton>
          </div>
        </div>
      )}
    </>
  );
}
