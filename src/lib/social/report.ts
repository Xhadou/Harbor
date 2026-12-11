import { socialPost } from "./client";

export const REPORT_REASONS = [
  "offensive-name",
  "offensive-content",
  "impersonation",
  "harassment",
  "spam",
  "other",
] as const;
export type ReportReason = (typeof REPORT_REASONS)[number];

/** Tell the service a profile breaks the rules; the person running Harbor reviews it. */
export function reportProfile(
  handle: string,
  reason: ReportReason,
  details: string,
): Promise<{ ok: boolean; duplicate?: boolean }> {
  return socialPost("/social/report", {
    handle: handle.trim().toLowerCase(),
    reason,
    details: details.trim().slice(0, 500),
  });
}
