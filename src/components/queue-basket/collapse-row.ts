/** Fades a row and closes the gap it leaves, then tells the list to drop it. */
export function collapseRow(row: HTMLElement | null | undefined, done: () => void): void {
  if (!row?.animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
    done();
    return;
  }
  row.style.overflow = "hidden";
  row.animate(
    [
      { height: `${row.offsetHeight}px`, opacity: 1 },
      { height: "0px", opacity: 0, paddingBlock: "0px", marginBlock: "0px" },
    ],
    { duration: 240, easing: "cubic-bezier(0.2,0.8,0.2,1)", fill: "forwards" },
  ).onfinish = done;
}
