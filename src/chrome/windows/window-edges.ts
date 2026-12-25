import { useEffect } from "react";
import { resizeWindow, type ResizeEdge } from "./window-actions";

const EDGE = 4;
/** The scroll bar is drawn 2 to 5 px from the edge it is on, and has to be left to the pointer. */
const EDGE_BESIDE_SCROLL_BAR = 2;
const CORNER = 10;

const CURSORS: Record<ResizeEdge, string> = {
  North: "ns",
  South: "ns",
  West: "ew",
  East: "ew",
  NorthWest: "nwse",
  SouthEast: "nwse",
  NorthEast: "nesw",
  SouthWest: "nesw",
};

/** The edge or corner of the window under a point of the page, in CSS pixels. */
export function edgeAt(
  x: number,
  y: number,
  width: number,
  height: number,
  rtl: boolean,
): ResizeEdge | null {
  const near = (size: number) => ({
    top: y < size,
    bottom: y >= height - size,
    left: x < size,
    right: x >= width - size,
  });
  const corner = near(CORNER);
  if (corner.top && corner.left) return "NorthWest";
  if (corner.top && corner.right) return "NorthEast";
  if (corner.bottom && corner.left) return "SouthWest";
  if (corner.bottom && corner.right) return "SouthEast";
  if (near(EDGE).top) return "North";
  if (near(EDGE).bottom) return "South";
  if (near(rtl ? EDGE_BESIDE_SCROLL_BAR : EDGE).left) return "West";
  if (near(rtl ? EDGE : EDGE_BESIDE_SCROLL_BAR).right) return "East";
  return null;
}

/**
 * A window without a system frame has no edges to take hold of, so the page has them. They are
 * only listened for: with anything laid over the page there, even transparent, WebView2 does not
 * let the scroll bars below be dragged.
 */
export function useWindowEdges(enabled: boolean): void {
  useEffect(() => {
    if (!enabled) return;
    const html = document.documentElement;
    const under = (e: PointerEvent) =>
      edgeAt(e.clientX, e.clientY, window.innerWidth, window.innerHeight, html.dir === "rtl");
    const show = (edge: ResizeEdge | null) => {
      const cursor = edge ? CURSORS[edge] : undefined;
      if (html.dataset.windowEdge === cursor) return;
      if (cursor) html.dataset.windowEdge = cursor;
      else delete html.dataset.windowEdge;
    };
    // With a button down something is being dragged, and it goes on over the edge.
    const onMove = (e: PointerEvent) => show(e.buttons === 0 ? under(e) : null);
    const onLeave = () => show(null);
    const onDown = (e: PointerEvent) => {
      const edge = e.button === 0 ? under(e) : null;
      if (!edge) return;
      // Prevented, no mousedown follows, for which the page, the top strip and Tauri listen.
      e.preventDefault();
      e.stopImmediatePropagation();
      resizeWindow(edge);
    };
    window.addEventListener("pointermove", onMove, true);
    window.addEventListener("pointerdown", onDown, true);
    html.addEventListener("pointerleave", onLeave);
    return () => {
      window.removeEventListener("pointermove", onMove, true);
      window.removeEventListener("pointerdown", onDown, true);
      html.removeEventListener("pointerleave", onLeave);
      show(null);
    };
  }, [enabled]);
}
