// The account menu's look, shared by the panels that open at the start of the app (sign-in,
// first-run setup, the PIN pads) so they read as one family: a rounded translucent panel,
// rows inset from its edge, hairline rules, letter-spaced section labels and the one thing
// the panel asks for as a soft button.

export const PANEL =
  "overflow-hidden rounded-2xl bg-elevated/90 ring-1 ring-edge backdrop-blur-xl shadow-[0_24px_60px_-18px_rgba(0,0,0,0.78),0_2px_10px_rgba(0,0,0,0.28)]";

// A row: inset from the panel's edge, with a rounded ground that comes up under the pointer.
export const PANEL_ROW =
  "flex w-full items-center gap-3 rounded-lg px-2.5 py-2 text-start text-[13.5px] text-ink-muted transition-colors duration-150 ease-[var(--ease-out)] hover:bg-raised hover:text-ink active:bg-raised/70";
export const PANEL_SUB_ROW =
  "flex w-full items-center gap-3 rounded-lg py-1.5 ps-[2.375rem] pe-2.5 text-start text-[13px] text-ink-subtle transition-colors duration-150 ease-[var(--ease-out)] hover:bg-raised hover:text-ink active:bg-raised/70";
// The one thing the panel asks for stands out from the rows as a soft button.
export const PANEL_ACTION =
  "flex w-full items-center justify-center gap-2 rounded-lg bg-ink/[0.07] px-2.5 py-2 text-[13.5px] font-medium text-ink transition-colors duration-150 ease-[var(--ease-out)] hover:bg-ink/[0.12] active:bg-ink/[0.16] disabled:pointer-events-none disabled:opacity-40";
// A quiet companion to the action: no ground until the pointer is over it.
export const PANEL_QUIET =
  "flex items-center justify-center gap-2 rounded-lg px-2.5 py-2 text-[13.5px] font-medium text-ink-muted transition-colors duration-150 ease-[var(--ease-out)] hover:bg-raised hover:text-ink active:bg-raised/70 disabled:pointer-events-none disabled:opacity-40";
export const PANEL_ICON = "shrink-0 text-ink-subtle";
export const PANEL_RULE = "mx-2 my-1.5 h-px bg-edge-soft";
export const PANEL_LABEL =
  "px-2.5 pb-1 pt-1 text-[10.5px] font-bold uppercase tracking-[0.16em] text-ink-subtle";
// A field inside a panel: a soft well rather than a boxed input.
export const PANEL_INPUT =
  "h-9 w-full rounded-lg bg-ink/[0.05] px-3 text-[13.5px] text-ink ring-1 ring-edge-soft placeholder:text-ink-subtle transition-[box-shadow,background-color] duration-150 focus:bg-ink/[0.07] focus:outline-none focus:ring-accent/70";
// A small round control in a panel's corner (close, back).
export const PANEL_CORNER_BUTTON =
  "grid h-7 w-7 shrink-0 place-items-center rounded-lg text-ink-subtle transition-colors duration-150 hover:bg-raised hover:text-ink disabled:opacity-40";
// A digit on a PIN pad inside a panel.
export const PANEL_KEY =
  "flex h-11 w-11 items-center justify-center rounded-full bg-ink/[0.06] text-[17px] font-medium tabular-nums text-ink ring-1 ring-edge-soft transition-[background-color,transform] duration-150 hover:bg-ink/[0.12] active:scale-95 active:bg-ink/[0.16] disabled:cursor-not-allowed disabled:opacity-40";
// A card inside a panel: a soft ground and a hairline, for a choice or a row that opens more.
export const PANEL_CARD = "rounded-xl bg-ink/[0.04] ring-1 ring-edge-soft";
export const PANEL_CARD_HOVER = "transition-colors duration-150 hover:bg-ink/[0.07]";
// The chosen one of several cards.
export const PANEL_CARD_ON = "rounded-xl bg-ink/[0.08] ring-1 ring-ink/30";
// A small secondary action (upload a photo, import, transfer).
export const PANEL_CHIP =
  "flex h-7 items-center gap-1.5 rounded-lg bg-ink/[0.06] px-2.5 text-[12.5px] font-medium text-ink-muted transition-colors duration-150 hover:bg-ink/[0.11] hover:text-ink disabled:opacity-60";
// A section's label, without the row inset PANEL_LABEL carries.
export const PANEL_SECTION_LABEL =
  "text-[10.5px] font-bold uppercase tracking-[0.16em] text-ink-subtle rtl:tracking-normal";
// The confirming half of an inline "Cancel / Confirm".
export const PANEL_CONFIRM =
  "rounded-md bg-ink/[0.1] px-2.5 py-1 text-[13px] font-semibold text-ink transition-colors duration-150 hover:bg-ink/[0.16] disabled:opacity-40";
// The one action at the foot of a panel that is wider than a menu (Create profile, Save).
export const PANEL_PRIMARY =
  "flex h-9 items-center justify-center gap-1.5 rounded-lg bg-ink/[0.1] px-4 text-[13.5px] font-semibold text-ink transition-colors duration-150 hover:bg-ink/[0.16] active:bg-ink/[0.2] disabled:cursor-not-allowed disabled:opacity-40";
