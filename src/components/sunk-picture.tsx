import type { ReactNode } from "react";

/**
 * A page's big picture: it fills the top of the positioned box it is put in and runs on below
 * it, behind what follows, which stays where it was. It goes up more slowly than the page
 * (`.sunk-picture` in index.css). What follows has to be positioned to lie over it: see
 * `.over-sunk-picture` for a column of parts, or give the one part `relative`.
 */
export function SunkPicture({
  children,
  shade = 1,
  className = "",
}: {
  /** The artwork, each part of it filling the box. */
  children: ReactNode;
  /** How strong the shade on the words' side is, from 0 to 1. */
  shade?: number;
  className?: string;
}) {
  return (
    <>
      <div aria-hidden="true" className={`sunk-picture ${className}`}>
        <div className="sunk-picture-art">{children}</div>
        <div className="sunk-picture-foot" />
        <div className="sunk-picture-side" style={{ opacity: shade }} />
      </div>
      {/* The picture lets the pointer through, for the rows over its foot. In its own room it is
          still something under the pointer: bare, that room would be a part of the page to
          right-click, or of the title bar to drag the window by. */}
      <div className="absolute inset-0" />
    </>
  );
}
