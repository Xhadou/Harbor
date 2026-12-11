// Ad reports are no longer collected (see lib/ad-report/submit.ts), so the button never shows.
export function shouldShowAdReport(_opts: {
  enabled: boolean;
  alwaysShow: boolean;
  isDirectStream: boolean;
  recentRelease: boolean;
}): boolean {
  return false;
}
