// The nearest size: a 1080p film without its black bars can be 1916 by 796.
export function realQualityLabel(width: number, height: number): string | null {
  const w = Math.round(width);
  const h = Math.round(height);
  if (w <= 0 && h <= 0) return null;
  if (h >= 1944 || w >= 3456) return "4K";
  if (h >= 1296 || w >= 2304) return "1440p";
  if (h >= 972 || w >= 1728) return "1080p";
  if (h >= 648 || w >= 1152) return "720p";
  if (h >= 432 || w >= 768) return "480p";
  return "SD";
}

const DV_TOKEN = /dolby\s*vision|\bdovi\b|\bdv\b/;
const HDR_TOKEN = /\bhdr10\+?\b|hdr10plus|\bhdr\b|\bhlg\b/;

export function hdrFormatLabel(
  hdrGamma: string,
  ...formats: Array<string | null | undefined>
): string | null {
  const q = formats.filter(Boolean).join(" ").toLowerCase();
  const isDv = DV_TOKEN.test(q);
  const isHdr10Plus = /hdr10\s*\+|hdr10plus/.test(q);
  if (hdrGamma === "pq" || hdrGamma === "hlg") return isDv ? "DV" : isHdr10Plus ? "HDR10+" : "HDR";
  if (hdrGamma) return null;
  if (isDv) return "DV";
  if (isHdr10Plus) return "HDR10+";
  if (HDR_TOKEN.test(q)) return "HDR";
  return null;
}
