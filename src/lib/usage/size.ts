import { useUiLanguage } from "@/lib/i18n/store";

const UNITS = ["byte", "kilobyte", "megabyte", "gigabyte", "terabyte"] as const;

/** Decimal, as disks and mobile plans count: 1 GB is 1 000 000 000 bytes. */
export function formatSize(bytes: number, language = "en"): string {
  let amount = Math.max(0, bytes);
  // Nothing is "0 MB".
  let unit = amount === 0 ? 2 : 0;
  // 999.96 MB would be written "1,000 MB".
  while (unit < UNITS.length - 1 && amount >= 999.5) {
    amount /= 1000;
    unit += 1;
  }
  const whole = unit < 2 || amount >= 100 || (unit === 2 && amount >= 10);
  return new Intl.NumberFormat(`${language}-u-nu-latn`, {
    style: "unit",
    unit: UNITS[unit],
    unitDisplay: "short",
    maximumFractionDigits: whole ? 0 : 1,
  }).format(amount);
}

export function useSize(): (bytes: number) => string {
  const language = useUiLanguage();
  return (bytes) => formatSize(bytes, language);
}

/** Kept to itself on a line of several: beside "4K", Arabic would take the "8.4" of "8.4 GB" away. */
export const apart = (part: string): string => `\u2068${part}\u2069`;

/** "2026-12-30" in the viewer's words. */
export function formatDay(day: string, language = "en"): string {
  const [year, month, date] = day.split("-").map(Number);
  return new Intl.DateTimeFormat(`${language}-u-nu-latn`, { dateStyle: "long" }).format(
    new Date(year, month - 1, date || 1),
  );
}
