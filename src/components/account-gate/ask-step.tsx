import { PencilOutlineIcon } from "@/components/icons/pencil-outline";
import { useT } from "@/lib/i18n";
import {
  answers,
  nameOf,
  ruleFor,
  stands,
  trouble,
  type Gate,
  type GateForm,
  type GatePlace,
} from "@/lib/account/gate-desk";
import { typedRecoveryKey } from "@/lib/account/recovery-key";
import { AccountTerms } from "@/views/account/account-terms";
import {
  StepButton,
  StepField,
  StepHead,
  StepLink,
  StepText,
  StepWord,
  useStepIds,
} from "./step-parts";
import { StepPart } from "./step-stage";

export type GateActions = {
  type: (what: Partial<Pick<Gate, "username" | "password" | "again" | "key">>) => void;
  next: () => void;
  rename: () => void;
  turn: (form: GateForm) => void;
  pasteKey: () => void;
};

const TITLES: Record<GateForm, Partial<Record<GatePlace["ask"], string>>> = {
  signIn: { name: "What's your username?", password: "What's your password?" },
  create: {
    name: "Choose a username",
    password: "Choose a password",
    again: "Enter it again",
    agree: "One last thing",
  },
  reset: {
    name: "What's your username?",
    key: "What's your recovery key?",
    password: "Choose a new password",
    again: "Enter it again",
  },
};

const TEXTS: Record<GateForm, string> = {
  signIn: "Sign in to pick up where you left off.",
  create: "Keep your settings and profiles in sync across your devices.",
  reset:
    "Enter your username and the recovery key you saved. We'll set a new password and sign you in.",
};

/** One question. `place` is the one this step is: the page may be on by now, while this still leaves. */
export function AskStep({
  gate,
  place,
  headingId,
  act,
}: {
  gate: Gate;
  place: GatePlace;
  headingId: string;
  act: GateActions;
}) {
  const t = useT();
  const ids = useStepIds();
  const { form, ask } = place;
  const here = stands(gate, place);
  const busy = here && gate.busy;
  const word = here ? trouble(gate) : null;
  const wrong = word && (word.kind === "detail" ? word.detail : t(word.key));
  const rule = ruleFor(place);

  const text = () => {
    if (place.form === gate.start.form && place.ask === gate.start.ask) {
      if (gate.ended) {
        const why = t("Nothing on this Mac is syncing. Sign in again and it carries on.");
        return `${t("You've been signed out.")} ${why}`;
      }
      if (gate.fromBefore) {
        return t(
          "Harbor now needs an account. Your profiles and settings on this Mac move into it.",
        );
      }
    }
    return ask === "name" ? t(TEXTS[form]) : null;
  };

  const field = {
    onGo: () => here && act.next(),
    lit: gate.form === form && answers(gate, ask),
    busy,
    wrong: !!wrong,
    describedBy: `${headingId} ${ids.word}`,
  };
  const type = (what: Parameters<GateActions["type"]>[0]) => here && act.type(what);
  const secret = form === "signIn" ? ("current-password" as const) : ("new-password" as const);

  return (
    <>
      <StepHead id={headingId} title={t(TITLES[form][ask] ?? "")} text={text()} />
      {/* As high as the line that stands there on a first step: the field keeps its place. */}
      {ask !== "name" && (
        <StepPart order={1} className="mt-2.5 flex h-[18px] items-center">
          <StepLink
            onClick={act.rename}
            disabled={gate.busy}
            title={t("Change")}
            className="flex min-w-0 items-center gap-[7px]"
          >
            <span className="sr-only">{t("Username")}: </span>
            <bdi className="min-w-0 truncate text-[15px]">{nameOf(gate)}</bdi>
            <PencilOutlineIcon size={12} className="shrink-0 opacity-75" />
            <span className="sr-only">, {t("Change")}</span>
          </StepLink>
        </StepPart>
      )}
      {ask === "agree" ? (
        <>
          <StepPart order={2} className="mt-[22px]">
            <StepText>
              {t(
                "We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password.",
              )}
            </StepText>
          </StepPart>
          <StepPart order={2} className="mt-3.5">
            <AccountTerms className="max-w-[400px] text-[13px] leading-[18px] text-ink-subtle" />
          </StepPart>
          <StepPart order={3} className="mt-[26px]">
            <StepButton title={t("Create my account")} busy={busy} onClick={act.next} />
          </StepPart>
          <StepPart order={3} className="mt-3">
            <StepWord trouble={wrong} />
          </StepPart>
        </>
      ) : (
        <>
          <StepPart order={2} className="mt-[26px]">
            {ask === "name" && (
              <StepField
                {...field}
                kind="username"
                label={t("Username")}
                value={gate.username}
                onChange={(username) => type({ username })}
              />
            )}
            {ask === "key" && (
              <StepField
                {...field}
                kind="key"
                label={t("Recovery key")}
                value={gate.key}
                onChange={(now) => type({ key: typedRecoveryKey(gate.key, now) })}
              />
            )}
            {ask === "password" && (
              <StepField
                {...field}
                kind={secret}
                username={nameOf(gate)}
                label={form === "reset" ? t("New password") : t("Password")}
                value={gate.password}
                onChange={(password) => type({ password })}
              />
            )}
            {ask === "again" && (
              <StepField
                {...field}
                kind={secret}
                username={nameOf(gate)}
                label={t("Re-enter password")}
                value={gate.again}
                onChange={(again) => type({ again })}
              />
            )}
          </StepPart>
          <StepPart order={3} className="mt-3">
            <StepWord id={ids.word} rule={rule && t(rule)} trouble={wrong} />
          </StepPart>
          <StepPart order={4} className="mt-1 min-h-8">
            {ask === "name" && (
              <StepLink
                disabled={gate.busy}
                onClick={() => act.turn(form === "signIn" ? "create" : "signIn")}
              >
                {form === "signIn" ? t("Create account") : t("Sign in instead")}
              </StepLink>
            )}
            {ask === "password" && form === "signIn" && (
              <StepLink disabled={gate.busy} onClick={() => act.turn("reset")}>
                {t("Forgot password?")}
              </StepLink>
            )}
            {ask === "key" && (
              <StepLink disabled={gate.busy} onClick={act.pasteKey}>
                {t("Paste")}
              </StepLink>
            )}
          </StepPart>
        </>
      )}
    </>
  );
}
