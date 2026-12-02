import { useEffect, useState } from "react";
import { CatAvatar } from "@/components/icons/cat-avatar";

export function AvatarImage({
  src,
  className,
  decoding,
}: {
  src?: string | null;
  className?: string;
  /** "sync" for a copy that must be drawn in the frame it is added (a morph's stand-in). */
  decoding?: "sync" | "async" | "auto";
}) {
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    setFailed(false);
  }, [src]);

  if (!src || failed) return <CatAvatar className={className} />;

  return (
    <img
      src={src}
      alt=""
      draggable={false}
      decoding={decoding}
      className={className}
      onError={() => setFailed(true)}
    />
  );
}
