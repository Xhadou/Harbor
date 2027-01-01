// Loaf: the phone apps' opening. frame(t) is a pure function of the time in seconds. The bread and the letters are
// three outlines with the same points (bun, loaf, word), and everything between them is a mix. export.mjs hands the
// outlines to Swift and Kotlin, which do what pose() does here.
(() => {
  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const mix = (a, b, t) => a + (b - a) * t;
  const span = (t, a, b) => clamp((t - a) / (b - a));
  const soft = (x) => x * x * (3 - 2 * x);
  const out = (x) => 1 - (1 - x) ** 3;
  const bump = (x) => Math.sin(Math.PI * x);
  // A damped spring from 0 to 1. f: swings a second, z: damping (1: none over).
  const spring = (t, f, z) => {
    if (t <= 0) return 0;
    const w = 2 * Math.PI * f;
    const d = w * Math.sqrt(1 - z * z);
    return 1 - Math.exp(-z * w * t) * (Math.cos(d * t) + ((z * w) / d) * Math.sin(d * t));
  };

  const line = (p, q) => (u) => [mix(p[0], q[0], u), mix(p[1], q[1], u)];
  const quad = (p, q, r) => (u) =>
    [0, 1].map((i) => (1 - u) ** 2 * p[i] + 2 * u * (1 - u) * q[i] + u * u * r[i]);
  const cubic = (p, q, r, s) => (u) =>
    [0, 1].map(
      (i) =>
        (1 - u) ** 3 * p[i] +
        3 * u * (1 - u) ** 2 * q[i] +
        3 * u * u * (1 - u) * r[i] +
        u ** 3 * s[i],
    );
  const steps = (k, g) => Array.from({ length: k + 1 }, (_, i) => g(i / k));

  // An outline as many short steps. Knows M, L, H, V, Q, C and Z.
  const trace = (d) => {
    const pts = [];
    let at = [0, 0];
    for (const [, c, rest] of d.matchAll(/([MLHVQCZ])([^MLHVQCZ]*)/g)) {
      const v = (rest.match(/-?[\d.]+/g) ?? []).map(Number);
      const p = Array.from({ length: v.length >> 1 }, (_, i) => [v[2 * i], v[2 * i + 1]]);
      const to = { H: [v[0], at[1]], V: [at[0], v[0]], Z: pts[0] }[c] ?? p[p.length - 1];
      if (c === "M") pts.push(to);
      else
        pts.push(
          ...steps(
            40,
            c === "Q" ? quad(at, ...p) : c === "C" ? cubic(at, ...p) : line(at, to),
          ).slice(1),
        );
      at = to;
    }
    return pts.slice(0, -1);
  };
  const even = (pts, k) => {
    const l = [0];
    for (let i = 1; i < pts.length; i++)
      l.push(l[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
    const all = l[l.length - 1];
    let j = 0;
    return Array.from({ length: k }, (_, i) => {
      const at = (i / k) * all;
      while (j < l.length - 2 && l[j + 1] <= at) j++;
      return line(pts[j], pts[j + 1])((at - l[j]) / (l[j + 1] - l[j] || 1));
    });
  };
  const turned = (p) =>
    p.reduce((s, q, i) => s + q[0] * p[(i + 1) % p.length][1] - p[(i + 1) % p.length][0] * q[1], 0);

  // The approved letters (words.js), on the word's own grid: 336 wide, the baseline at 0.
  // [outline, x, its corners: foot left, foot right, head right, head left]
  const LETTERS = [
    [
      "M0 -91Q0 -106 15 -106H20Q35 -106 35 -91V-33H59Q74 -33 74 -18V-15Q74 0 59 0H15Q0 0 0 -15Z",
      0,
      [
        [4, -4],
        [70, -4],
        [31, -102],
        [4, -102],
      ],
    ],
    [
      "M16 0Q0 0 0 -17C0 -52 17 -72 45 -72C73 -72 90 -52 90 -17Q90 0 74 0Z",
      82,
      [
        [4, -4],
        [86, -4],
        [70, -65],
        [20, -65],
      ],
    ],
    [
      "M16 0Q0 0 0 -17C0 -52 17 -72 46 -72H70Q85 -72 85 -57V-15Q85 0 70 0Z",
      180,
      [
        [4, -4],
        [81, -4],
        [81, -68],
        [20, -65],
      ],
    ],
    [
      "M12 -15V-42H9Q0 -42 0 -51V-59Q0 -68 9 -68H12V-70C12 -94 25 -106 47 -106H53Q64 -106 64 -95V-88Q64 -77 54 -77Q46 -77 46 -69V-68H54Q63 -68 63 -59V-51Q63 -42 54 -42H46V-15Q46 0 31 0H27Q12 0 12 -15Z",
      273,
      [
        [16, -4],
        [42, -4],
        [61, -103],
        [22, -95],
      ],
    ],
  ];
  const WORD = 336;
  const SIDE = 32; // points on each of an outline's four sides
  const CAP = 45; // the loaf's round end is half an o
  const word = LETTERS.map(([d, x, corners]) => {
    const pts = trace(d);
    if (turned(pts) > 0) pts.reverse();
    const far = (q, c) => Math.hypot(q[0] - c[0], q[1] - c[1]);
    const at = corners.map((c) => pts.reduce((b, q, i) => (far(q, c) < far(pts[b], c) ? i : b), 0));
    return at.flatMap((from, s) => {
      const run = [pts[from]];
      for (let i = from; i !== at[(s + 1) % 4];) run.push(pts[(i = (i + 1) % pts.length)]);
      return even(run, SIDE).map(([px, py]) => [px + x, py]);
    });
  });
  // The loaf in the four pieces that become the letters; 90 wide it is the plain bun.
  const bread = (w, rise) => {
    const x0 = (WORD - w) / 2;
    const room = Math.max(w - 2 * CAP, 0.001);
    const cuts = [78, 176, 269].map((c) => x0 + CAP + ((c - CAP) / (WORD - 2 * CAP)) * room);
    const crest = (x) => -72 - rise * 4 * ((x - x0 - CAP) / room) * (1 - (x - x0 - CAP) / room);
    const top = (from, to) => steps(12, (u) => [mix(from, to, u), crest(mix(from, to, u))]);
    const end = steps(40, cubic([45, -72], [17, -72], [0, -52], [0, -17]));
    const foot = steps(12, quad([0, -17], [0, 0], [16, 0]));
    const left = ([x, y]) => [x0 + x, y];
    const right = ([x, y]) => [x0 + w - x, y];
    const edge = (x) => steps(4, line([x, 0], [x, crest(x)]));
    return [0, 1, 2, 3].map((i) => {
      const l = i ? cuts[i - 1] : x0 + 16;
      const r = i < 3 ? cuts[i] : x0 + w - 16;
      const up = i < 3 ? edge(r) : [...end.slice(20), ...foot].reverse().map(right);
      const down = i ? edge(l).reverse() : [...end.slice(20), ...foot].map(left);
      const over = [
        ...(i < 3 ? [] : end.slice(0, 21).reverse().map(right)),
        ...top(i < 3 ? r : x0 + w - CAP, i ? l : x0 + CAP),
        ...(i ? [] : end.slice(0, 21).map(left)),
      ];
      return [steps(4, line([l, 0], [r, 0])), up, over, down].flatMap((s) => even(s, SIDE));
    });
  };
  const same = (d) => {
    const pts = even(trace(d), 48);
    return turned(pts) > 0 ? pts.reverse() : pts;
  };
  const shapes = {
    bun: bread(90, 0),
    loaf: bread(WORD, 4),
    word,
    ears: [
      same("M8 -44L11 -92Q12 -100 19 -96L38 -80L47 -72V-44Z"),
      same("M82 -44L79 -92Q78 -100 71 -96L52 -80L43 -72V-44Z"),
    ].map((e) => e.map(([x, y]) => [x + 82, y])),
  };

  // When what happens, in seconds. The word stands from `stands` on; it leaves once the app is there.
  const T = {
    gather: 0.08,
    stretch: 0.3,
    slice: 0.66,
    each: 0.055,
    ears: 1.08,
    eyes: 1.3,
    twitch: 1.62,
    stands: 2,
    // After it is told to leave: the word goes, then the black behind it.
    wordGone: 0.24,
    pageFrom: 0.2,
    gone: 0.58,
  };
  const LEAN = [-5, -2.5, 2.5, 6];
  const ROOTS = [
    [104, -58],
    [150, -58],
  ];
  // A cut from its upper end down to its lower one.
  const CUTS = [
    [138, -58, 117, -13],
    [232, -58, 211, -13],
  ];

  const turn = ([x, y], deg, [cx, cy], dy, sx = 1, sy = 1) => {
    const r = (deg * Math.PI) / 180;
    const X = (x - cx) * sx;
    const Y = (y - cy) * sy;
    return [cx + X * Math.cos(r) - Y * Math.sin(r), cy + X * Math.sin(r) + Y * Math.cos(r) + dy];
  };
  function pose(t) {
    // The bun gathers itself, then runs out to both sides. What it gains in width it loses in height, and gets back.
    const gather =
      soft(span(t, T.gather, T.stretch)) * (1 - soft(span(t, T.stretch, T.stretch + 0.14)));
    const run = spring(t - T.stretch, 1.75, 0.62);
    const wide = mix(gather * 0.08, 1, run);
    const high =
      1 -
      gather * 0.24 -
      bump(span(t, T.stretch, T.stretch + 0.34)) * 0.15 +
      soft(span(t, T.stretch + 0.1, T.slice)) * 0.11;
    const since = (i) => t - T.slice - i * T.each;
    const hop = (i) => -bump(span(since(i), 0, 0.36)) * 9;
    const letters = shapes.word.map((to, i) => {
      const k = spring(since(i), 1.9, 0.56);
      const lean = bump(span(since(i), 0, 0.42)) * LEAN[i];
      const foot = [(to[0][0] + to[SIDE][0]) / 2, 0];
      return to.map((p, j) => {
        const a = shapes.bun[i][j];
        const b = shapes.loaf[i][j];
        return turn(
          [mix(mix(a[0], b[0], wide), p[0], k), mix(mix(a[1], b[1], wide) * high, p[1], k)],
          lean,
          foot,
          hop(i),
        );
      });
    });
    const ears = shapes.ears.map((e, i) => {
      const k = spring(t - T.ears - i * 0.07, 2.5, 0.42);
      const flick = i ? Math.sin(2 * Math.PI * span(t, T.twitch, T.twitch + 0.22)) * 9 : 0;
      const sx = mix(0.2, 1, Math.min(1, k * 1.6)) * Math.max(1, k);
      return e.map((p) =>
        turn(p, (1 - k) * (i ? -26 : 26) + flick, ROOTS[i], hop(1), sx, Math.max(0.001, k)),
      );
    });
    // The cuts are drawn from the top, then open like eyes.
    const cuts = CUTS.map(([x1, y1, x2, y2], i) => {
      const u = out(span(t, T.eyes - 0.14 + i * 0.05, T.eyes + 0.1 + i * 0.05));
      const w = u * (1.2 + 12.8 * Math.max(0, spring(t - T.eyes - i * 0.05, 1.9, 0.5)));
      return [x1, y1, mix(x1, x2, u), mix(y1, y2, u), w];
    });
    return { letters, ears, cuts };
  }

  // A baker's cut, `w` wide at its middle (marks.js).
  const leaf = ([x1, y1, x2, y2, w]) => {
    const l = Math.hypot(x2 - x1, y2 - y1) || 1;
    const nx = (-(y2 - y1) / l) * w;
    const ny = ((x2 - x1) / l) * w;
    const mx = (x1 + x2) / 2;
    const my = (y1 + y2) / 2;
    return `M${x1} ${y1}Q${mx + nx} ${my + ny} ${x2} ${y2}Q${mx - nx} ${my - ny} ${x1} ${y1}Z`;
  };
  const closed = (pts) => `M${pts.map((p) => p.map((v) => v.toFixed(2)).join(" ")).join("L")}Z`;
  // `left`: seconds since it was told to leave.
  function frame(t, left = t - T.stands) {
    const p = pose(Math.min(t, T.stands));
    const go = soft(span(left, 0, T.wordGone));
    return {
      body: [...p.letters, ...p.ears].map(closed).join(""),
      cuts: p.cuts.map(leaf).join(""),
      word: 1 - go,
      scale: 1 + 0.04 * go,
      cover: 1 - soft(span(left, T.pageFrom, T.gone)),
    };
  }
  globalThis.LoafLaunch = { frame, pose, shapes, leaf, T, SIDE, WORD };
})();
