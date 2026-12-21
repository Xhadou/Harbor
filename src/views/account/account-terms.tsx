import { Fragment } from "react";
import { useT } from "@/lib/i18n";
import { PRIVACY_URL, TERMS_URL } from "@/lib/updater/release-links";
import { openUrl } from "@/lib/window";

const LINKS: Record<string, { label: string; url: string }> = {
  "{terms}": { label: "Terms of Use", url: TERMS_URL },
  "{privacy}": { label: "Privacy Policy", url: PRIVACY_URL },
};

/** What making an account agrees to, with both documents a press away. */
export function AccountTerms({ className }: { className: string }) {
  const t = useT();
  // The names go in as buttons, wherever the language puts them.
  const parts = t("By creating an account you agree to the {terms} and the {privacy}.", {
    terms: "{terms}",
    privacy: "{privacy}",
  }).split(/(\{terms\}|\{privacy\})/);
  return (
    <p className={className}>
      {parts.map((part, i) => {
        const link = LINKS[part];
        if (!link) return <Fragment key={i}>{part}</Fragment>;
        return (
          <button
            key={i}
            type="button"
            onClick={() => void openUrl(link.url)}
            className="font-medium text-ink-muted underline underline-offset-2 transition-colors hover:text-ink"
          >
            {t(link.label)}
          </button>
        );
      })}
    </p>
  );
}
