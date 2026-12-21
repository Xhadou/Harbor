import { useState } from "react";
import { passwordErrorMessage } from "@/lib/account/error-messages";
import { deleteIdentity } from "@/lib/account/identity";
import { useT } from "@/lib/i18n";
import {
  ModalButton,
  ROW_ACTION_DANGER,
  SettingGroup,
  SettingRow,
  SettingsModal,
} from "@/views/settings/kit";
import { PasswordField } from "./fields";

/** Deletes the Harbor account for good, once its password has been typed again. */
export function DeleteAccountRow({ username }: { username: string }) {
  const t = useT();
  const [open, setOpen] = useState(false);
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const close = () => {
    setOpen(false);
    setPassword("");
    setError(null);
  };

  const submit = async () => {
    if (busy || !password) return;
    setBusy(true);
    setError(null);
    try {
      // The app closes behind the sign-in page once the account is gone, taking this with it.
      await deleteIdentity(password);
    } catch (e) {
      const said = passwordErrorMessage(e);
      setError(said.kind === "built-in" ? t(said.key) : said.detail);
      setBusy(false);
    }
  };

  return (
    <SettingGroup>
      <SettingRow
        label={t("Delete Harbor account")}
        desc={t("Removes the account and everything stored with it.")}
      >
        <button type="button" onClick={() => setOpen(true)} className={ROW_ACTION_DANGER}>
          {t("Delete")}
        </button>
      </SettingRow>
      <SettingsModal
        open={open}
        onClose={close}
        dismissible={!busy}
        width={480}
        title={t("Delete Harbor account")}
        sub={t(
          "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this Mac, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.",
          { username },
        )}
        actions={
          <>
            <ModalButton ghost onClick={busy ? undefined : close}>
              {t("Cancel")}
            </ModalButton>
            <button
              type="button"
              onClick={() => void submit()}
              disabled={!password || busy}
              aria-busy={busy}
              className={ROW_ACTION_DANGER}
            >
              {busy ? t("Working…") : t("Delete")}
            </button>
          </>
        }
      >
        <PasswordField
          label={t("Password")}
          value={password}
          onChange={(v) => {
            setPassword(v);
            setError(null);
          }}
          onEnter={() => void submit()}
          autoFocus
          hint={error ?? undefined}
          tone="danger"
        />
      </SettingsModal>
    </SettingGroup>
  );
}
