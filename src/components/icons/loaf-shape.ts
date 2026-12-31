/** The cat, on a grid of 100 (docs/identity/v2/marks.js and icon.js). */
export const LOAF_BODY =
  "M18 84Q6 84 6 71C6 56 9 45 16.5 36L18.5 17Q19.5 10.5 25.5 14L39 23Q50 20.8 61 23L74.5 14Q80.5 10.5 81.5 17L83.5 36C91 45 94 56 94 71Q94 84 82 84Z";
/** The browned top, to be cut to the body. */
export const LOAF_CRUST = "M0 0H100V51Q84 38 50 37.5Q16 38 0 51Z";
export const LOAF_NOSE = "M46 65.5Q50 63.7 54 65.5Q54.4 68.9 50 71.1Q45.6 68.9 46 65.5Z";

/** `small` is the drawing for 32 px and below, with heavier parts and no nose. */
export const LOAF_FACE = {
  full: {
    cuts: "M34 46Q41.77 38.01 40 27Q32.23 34.99 34 46ZM47 46Q54.77 38.01 53 27Q45.23 34.99 47 46ZM60 46Q67.77 38.01 66 27Q58.23 34.99 60 46Z",
    eyes: "M20.5 62C23.3 68.3 31.7 68.3 34.5 62M65.5 62C68.3 68.3 76.7 68.3 79.5 62",
    lid: 4.6,
  },
  small: {
    cuts: "M32 50Q41.81 39.13 38 25Q28.19 35.87 32 50ZM47 50Q56.81 39.13 53 25Q43.19 35.87 47 50ZM62 50Q71.81 39.13 68 25Q58.19 35.87 62 50Z",
    eyes: "M19.5 62C22.7 69.2 32.3 69.2 35.5 62M64.5 62C67.7 69.2 77.3 69.2 80.5 62",
    lid: 7,
  },
};
