import { Lock, Settings } from "lucide-react";
import { useEffect, useState } from "react";
import type { NativeOriginRect } from "@/chrome/mac/native-events";
import { offerBellPlace } from "./shell-bell-place";
import { shellBus } from "./shell-bus";
import type { ShellAccount, ShellRow } from "./shell-types";

/** The control's place in the window, from the side the sidebar is on and from the bottom. */
function originOf(el: HTMLElement): NativeOriginRect {
  const box = el.getBoundingClientRect();
  const rtl = document.documentElement.dir === "rtl";
  return {
    left: rtl ? window.innerWidth - box.right : box.left,
    bottom: window.innerHeight - box.bottom,
    width: box.width,
    height: box.height,
  };
}

/** The foot of the sidebar: the profile, the bell, and Settings, which opens out of its gear. */
export function ShellFoot({
  account,
  settings,
}: {
  account: ShellAccount | undefined;
  settings: ShellRow | null;
}) {
  return (
    <div className="shell-foot">
      {account && (
        <button
          type="button"
          className="shell-account no-press"
          // The menu closes itself on a press outside it, which this is: left to do so, the
          // click that follows would open it again.
          onMouseDown={(e) => e.nativeEvent.stopPropagation()}
          onClick={() => shellBus.report("sidebar-account", {})}
        >
          <AccountPicture account={account} />
          <span className="shell-row-title">{account.name}</span>
        </button>
      )}
      <span className="shell-bell-place" ref={offerBellPlace} />
      {settings && (
        <button
          type="button"
          className="shell-gear no-press"
          title={settings.title}
          aria-label={settings.title}
          aria-current={settings.active ? "page" : undefined}
          onClick={(e) =>
            shellBus.report("sidebar-select", { id: settings.id, from: originOf(e.currentTarget) })
          }
        >
          {settings.gated ? (
            <Lock aria-hidden size={14} strokeWidth={2.2} />
          ) : (
            <Settings aria-hidden size={16} strokeWidth={1.9} />
          )}
        </button>
      )}
    </div>
  );
}

function AccountPicture({ account }: { account: ShellAccount }) {
  const [broken, setBroken] = useState(false);
  useEffect(() => setBroken(false), [account.image]);
  if (account.image && !broken) {
    return (
      <img
        src={account.image}
        alt=""
        className="shell-face"
        style={account.color ? { outlineColor: account.color } : undefined}
        onError={() => setBroken(true)}
      />
    );
  }
  return (
    <span
      className="shell-face"
      style={{ backgroundColor: account.color ?? "#6e6e73" }}
      aria-hidden
    >
      {account.initials}
    </span>
  );
}
