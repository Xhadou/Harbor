import { useState, type Dispatch, type SetStateAction } from "react";

/**
 * Whether the search box is open. While `blocked` (a child's profile is on, or nobody has
 * been picked yet) it is shut and every request to open it is dropped, whichever shortcut,
 * menu or toolbar asked; it does not come back by itself afterwards.
 */
export function useSearchOpenState(
  blocked: boolean,
): readonly [boolean, Dispatch<SetStateAction<boolean>>] {
  const [open, setOpen] = useState(false);
  if (blocked && open) setOpen(false);
  return [open && !blocked, setOpen];
}
