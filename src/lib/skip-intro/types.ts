export type SkipKind = "intro" | "outro" | "recap" | "ad";
export type SkipSource = "aniskip" | "introdb" | "skipdb" | "introdb-app" | "chapters" | "adcorpus";

export type SkipSegment = {
  kind: SkipKind;
  startSec: number;
  endSec: number;
  source: SkipSource;
  /** A next-episode preview after the credits: skipped like credits, never standing in for them. */
  preview?: boolean;
};
