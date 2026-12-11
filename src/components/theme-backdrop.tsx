import { useView } from "@/lib/view";

export function ThemeBackdrop() {
  const { player } = useView();

  // Back as soon as the player is closed, under a player still leaving: the page fades in
  // with it (lib/player-leave.ts), so it must not stand over the video before that.
  if (player) return null;

  return <div data-theme-backdrop className="pointer-events-none fixed inset-0 -z-30 bg-canvas" />;
}
