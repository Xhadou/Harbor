// Loaf: static marks. Every mark is drawn on a 100 x 100 grid.
// c = { body, cut, ink, crumb, crust }: "cut" is whatever shows through a score.
(() => {
  // A baker's score: a leaf-shaped opening from (x1,y1) to (x2,y2), w wide at its middle.
  const score = (x1, y1, x2, y2, w) => {
    const mx = (x1 + x2) / 2;
    const my = (y1 + y2) / 2;
    const l = Math.hypot(x2 - x1, y2 - y1);
    const nx = (-(y2 - y1) / l) * w;
    const ny = ((x2 - x1) / l) * w;
    return `M${x1} ${y1}Q${mx + nx} ${my + ny} ${x2} ${y2}Q${mx - nx} ${my - ny} ${x1} ${y1}Z`;
  };
  const line = (d, w, color) =>
    `<path d="${d}" fill="none" stroke="${color}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>`;
  const fill = (d, color) => `<path d="${d}" fill="${color}"/>`;

  const DOME =
    "M18 84Q6 84 6 71C6 56 9 45 16.500 36L18.500 17Q19.500 10.500 25.500 14L39 23Q50 20.800 61 23L74.500 14Q80.500 10.500 81.500 17L83.500 36C91 45 94 56 94 71Q94 84 82 84Z";
  const nose = (x, y, k, color) =>
    fill(
      `M${x - 4 * k} ${y}Q${x} ${y - 1.8 * k} ${x + 4 * k} ${y}Q${x + 4.4 * k} ${y + 3.4 * k} ${x} ${y + 5.6 * k}Q${x - 4.4 * k} ${y + 3.4 * k} ${x - 4 * k} ${y}Z`,
      color,
    );
  // open lifts one lid: a sleeping mark that checks who is there.
  const shut = (x, y, r, w, color, open = 0) =>
    open > 0.5
      ? `<ellipse cx="${x}" cy="${y + 1}" rx="${r * 0.72}" ry="${r * 0.95}" fill="${color}"/>`
      : line(
          `M${x - r} ${y}C${x - r * 0.6} ${y + r * 0.9} ${x + r * 0.6} ${y + r * 0.9} ${x + r} ${y}`,
          w,
          color,
        );

  // small = the redrawn cut for 32 px and below: fewer, heavier parts.
  // small = 2 is for 16 px, where only one idea survives: the sleeping eyes.
  const crown = (c, small, m = {}) =>
    fill(DOME, c.body) +
    (small === 2
      ? shut(29, 54, 10, 9, c.ink) + shut(71, 54, 10, 9, c.ink)
      : crownFace(c, small, m));
  const crownFace = (c, small, m) =>
    (small ? [-15, 0, 15] : [-13, 0, 13])
      .map((x) =>
        fill(score(47 + x, small ? 50 : 46, 53 + x, small ? 25 : 27, small ? 7.5 : 5), c.cut),
      )
      .join("") +
    shut(27.5, small ? 62 : 60, small ? 8 : 7, small ? 7 : 4.6, c.ink) +
    shut(72.5, small ? 62 : 60, small ? 8 : 7, small ? 7 : 4.6, c.ink, m.peek) +
    (small ? "" : nose(50, 63.5, 1, c.ink));

  const sliced = (c, small, m = {}) => {
    const g = small ? 1.6 : 0;
    return (
      `<g transform="translate(${-(m.open || 0) * 5} 0) rotate(${-(m.open || 0) * 4} 12 83)">` +
      fill(`M${21 - g} 37C8 40 3 52 3 67V72Q3 83 14 83H${16.5 - g}Z`, c.body) +
      `</g><g transform="translate(${-(m.open || 0) * 2} ${-(m.hop || 0) * 6})">` +
      fill(
        `M${26.5 + g} 35.500L${22 + g} 83H${36 - g}L${41 - g} 32.500Q33 33 ${26.5 + g} 35.500Z`,
        c.body,
      ) +
      "</g>" +
      fill(
        "M46.500 32.300L41.500 83H85Q97 83 97 71V56Q97 47 94.500 41L93.500 19Q93 12.500 87 16L77 23.500Q71 22.300 65 23.500L55.500 16Q49.500 12.500 48.800 19Z",
        c.body,
      ) +
      shut(59, small ? 54 : 53, small ? 6.6 : 5.8, small ? 6.6 : 4.4, c.ink) +
      shut(83, small ? 54 : 53, small ? 6.6 : 5.8, small ? 6.6 : 4.4, c.ink, m.peek) +
      (small ? "" : nose(71, 56.5, 0.85, c.ink))
    );
  };

  // Seen from the row behind: no face, ears up, the tail lying along the floor.
  const backrow = (c, small, m = {}) =>
    line(
      `M70 80.500H88Q97 80.500 ${96.5 - (m.tail || 0) * 3} ${71.5 - (m.tail || 0) * 9}Q${96 - (m.tail || 0) * 4} ${65 - (m.tail || 0) * 17} ${90 + (m.tail || 0) * 6} ${66 - (m.tail || 0) * 24}`,
      9,
      c.body,
    ) +
    fill(
      "M17 85Q4 85 4 73C4 58 11 49 21 43L22.500 24Q23.500 17.500 29 21.500L38.500 29.500Q45 28 51.500 29.500L61 21.500Q66.500 17.500 67.500 24L69 43C79 49 86 58 86 73Q86 85 73 85Z",
      c.body,
    ) +
    (small ? [-17, 0, 17] : [-16, 0, 16])
      .map((x) => fill(score(40.5 + x, 73, 49.5 + x, 49, small ? 9 : 6.4), c.cut))
      .join("");

  const longL = (c, small, m = {}) =>
    line(
      `M21.500 60V27C${21.5 - (m.tail || 0) * 3} 13 ${34 - (m.tail || 0) * 15} ${8.5 - (m.tail || 0) * 3} ${40.5 - (m.tail || 0) * 31} ${16 - (m.tail || 0) * 5}`,
      16,
      c.body,
    ) +
    fill(
      "M13.500 56H29.500C31 56 32 54 34 52C40 46 47 43 54.500 42L56 25Q57 19 62.500 22.500L71.500 29.500Q76 28.700 80.500 29.500L89.500 22.500Q95 19 96 25L97 44Q98.500 50 98.500 60V72Q98.500 86 84.500 86H27.500Q13.500 86 13.500 72Z",
      c.body,
    ) +
    shut(65.5, small ? 58 : 57, small ? 5.6 : 5, small ? 6 : 4, c.ink) +
    shut(86.5, small ? 58 : 57, small ? 5.6 : 5, small ? 6 : 4, c.ink, m.peek) +
    (small
      ? ""
      : nose(76, 60, 0.72, c.ink) +
        [0, 9, 18]
          .map((x) => fill(score(27.5 + x, 78, 32 + x, 64 - x * 0.12, 3.4), c.cut))
          .join(""));

  const heel = (c, small, m = {}) => {
    const slice =
      "M18.500 50C8 45 7.500 36 9.500 27L15 9Q17.500 3 23 7L36.500 17.500Q50 14.500 63.500 17.500L77 7Q82.500 3 85 9L90.500 27C92.500 36 92 45 81.500 50V77Q81.500 90 68.500 90H31.500Q18.500 90 18.500 77Z";
    return (
      fill(slice, c.body) +
      `<g transform="translate(50 53) scale(${small ? 0.76 : 0.81}) translate(-50 -52)">${fill(slice, c.crumb)}</g>` +
      shut(35.5, small ? 54 : 53, small ? 6.6 : 5.6, small ? 7 : 4.6, c.inkOnCrumb || c.ink) +
      shut(
        64.5,
        small ? 54 : 53,
        small ? 6.6 : 5.6,
        small ? 7 : 4.6,
        c.inkOnCrumb || c.ink,
        m.peek,
      ) +
      (small ? "" : nose(50, 57, 0.9, c.inkOnCrumb || c.ink))
    );
  };

  const list = [
    ["crown", "Crown", crown],
    ["sliced", "Sliced", sliced],
    ["backrow", "Back Row", backrow],
    ["longl", "Long L", longL],
    ["heel", "Heel", heel],
  ].map(([id, name, draw]) => ({ id, name, draw }));

  window.LoafMarks = { list, score, line, fill, nose, shut, DOME };
})();
