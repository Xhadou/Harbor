/** The switch at the end of a panel row; the row it sits in says what it is for. */
export function PanelSwitch({ on }: { on: boolean }) {
  return (
    <span
      aria-hidden
      className={`relative block h-[22px] w-[38px] shrink-0 rounded-full transition-colors duration-300 ease-[var(--ease-out)] ${
        on ? "bg-accent" : "bg-ink/20"
      }`}
    >
      <span
        className={`absolute start-[2px] top-[2px] h-[18px] w-[18px] rounded-full shadow-[0_1px_3px_rgba(0,0,0,0.35)] transition-[translate,background-color] duration-300 ease-[var(--ease-out)] ${
          on ? "translate-x-4 bg-white rtl:-translate-x-4" : "bg-ink/85"
        }`}
      />
    </span>
  );
}
