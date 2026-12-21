/**
 * Every way into Settings goes through here. While a profile's locks are on, the PIN stands in
 * front: Settings is where the locks are changed, and the sidebar's gear is only one of its doors
 * (a shortcut, the menu bar and a dozen "open settings" buttons are others).
 */
type Hold = (open: () => void) => void;

let hold: Hold | null = null;

/** Puts `ask` in front of Settings; it is handed what opens it. Returns a stop. */
export function holdSettings(ask: Hold): () => void {
  hold = ask;
  return () => {
    if (hold === ask) hold = null;
  };
}

export function enterSettings(open: () => void): void {
  if (hold) hold(open);
  else open();
}
