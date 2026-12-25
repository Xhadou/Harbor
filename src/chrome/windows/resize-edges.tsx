import { useWindowFullscreen } from "@/lib/use-window-fullscreen";
import { resizeWindow, type ResizeEdge } from "./window-actions";

// The scroll bar is drawn 2 to 5 px from the edge it is on, and has to be left to the pointer.
const EDGES: ReadonlyArray<{ edge: ResizeEdge; className: string }> = [
  { edge: "North", className: "inset-x-0 top-0 h-1 cursor-ns-resize" },
  { edge: "South", className: "inset-x-0 bottom-0 h-1 cursor-ns-resize" },
  { edge: "West", className: "inset-y-0 left-0 w-1 rtl:w-0.5 cursor-ew-resize" },
  { edge: "East", className: "inset-y-0 right-0 w-1 ltr:w-0.5 cursor-ew-resize" },
  { edge: "NorthWest", className: "left-0 top-0 h-2.5 w-2.5 cursor-nwse-resize" },
  { edge: "NorthEast", className: "right-0 top-0 h-2.5 w-2.5 cursor-nesw-resize" },
  { edge: "SouthWest", className: "bottom-0 left-0 h-2.5 w-2.5 cursor-nesw-resize" },
  { edge: "SouthEast", className: "bottom-0 right-0 h-2.5 w-2.5 cursor-nwse-resize" },
];

/** A window without a system frame has no edges to take hold of, so the page has them. */
export function ResizeEdges({ maximized }: { maximized: boolean }) {
  const fullscreen = useWindowFullscreen();
  if (fullscreen || maximized) return null;
  return (
    <div className="window-edges" data-tauri-drag-region="false" aria-hidden>
      {EDGES.map(({ edge, className }) => (
        <div
          key={edge}
          className={`pointer-events-auto absolute ${className}`}
          onPointerDown={(e) => {
            if (e.button === 0) resizeWindow(edge);
          }}
        />
      ))}
    </div>
  );
}
