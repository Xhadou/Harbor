import { useEffect, useState } from "react";
import { fetchMe } from "@/lib/account/identity";
import { currentAuthor, isAccountOwnerProfile, subscribeAuthor } from "@/lib/theme-auth";
import { useT } from "@/lib/i18n";
import { Section } from "@/views/settings/shared";
import { RecoveryReveal } from "./recovery-reveal";
import { AccountAuthForm } from "./account-auth-form";
import { AccountIdentityCard } from "./account-identity-card";
import { VaultUnlockCard } from "./vault-unlock-card";
import { ActiveSessions } from "./active-sessions";
import { DeleteAccountRow } from "./delete-account-row";
import { SignedOutHero } from "./signed-out-hero";

export function HarborAccountPanel() {
  const t = useT();
  const [author, setAuthor] = useState(currentAuthor);
  const [reveal, setReveal] = useState<string | null>(null);
  const [authOpen, setAuthOpen] = useState(false);
  const [authMode, setAuthMode] = useState<"register" | "signin">("register");

  useEffect(() => subscribeAuthor(() => setAuthor(currentAuthor())), []);

  useEffect(() => {
    if (author) void fetchMe();
  }, [author?.id]);

  useEffect(() => {
    if (author) setAuthOpen(false);
  }, [author]);

  if (!author) {
    return (
      <>
        {authOpen ? (
          <AccountAuthForm
            inline
            initialMode={authMode}
            onRecovery={setReveal}
            onClose={() => setAuthOpen(false)}
          />
        ) : (
          <SignedOutHero
            onSignIn={(mode) => {
              setAuthMode(mode);
              setAuthOpen(true);
            }}
          />
        )}
        {reveal && <RecoveryReveal code={reveal} onDone={() => setReveal(null)} />}
      </>
    );
  }

  return (
    <Section title={t("Harbor account")}>
      <AccountIdentityCard author={author} />
      <VaultUnlockCard />
      <ActiveSessions />
      {isAccountOwnerProfile() && <DeleteAccountRow username={author.username} />}
      {authOpen && <AccountAuthForm onRecovery={setReveal} onClose={() => setAuthOpen(false)} />}
      {reveal && <RecoveryReveal code={reveal} onDone={() => setReveal(null)} />}
    </Section>
  );
}
