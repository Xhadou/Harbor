import { Lock } from "lucide-react";
import type { ReactNode } from "react";
import { AvatarImage } from "@/components/avatar-image";

/** Whose PIN is asked for: their picture as Who's watching shows it, with the lock on it. */
export function PinFace({
  color,
  avatar,
  picture,
  small = false,
}: {
  color: string;
  avatar?: string | null;
  /** In place of `avatar`, where the picture is drawn another way (Nuvio's). */
  picture?: ReactNode;
  small?: boolean;
}) {
  return (
    <span data-pin-face="" className="relative inline-flex">
      <span
        data-profile-avatar=""
        className={`flex items-center justify-center overflow-hidden rounded-full bg-elevated ${small ? "h-16 w-16" : "h-24 w-24"}`}
        style={{ boxShadow: `0 0 0 ${small ? 2 : 3}px ${color}` }}
      >
        {picture ?? <AvatarImage src={avatar} className="h-full w-full object-cover" />}
      </span>
      <span
        className={`absolute flex items-center justify-center rounded-full bg-canvas text-ink shadow-md ring-1 ring-edge ${small ? "-bottom-1 -end-1 h-6 w-6" : "-bottom-1 -end-1 h-7 w-7"}`}
      >
        <Lock size={small ? 11 : 13} strokeWidth={2.4} />
      </span>
    </span>
  );
}
