// Loaf: the mascot. draw(pose) is a pure function from numbers to SVG, so any frame can be
// reproduced exactly: in the page, in a video, or later in Swift and Kotlin.
(() => {
  const { score, nose } = window.LoafMarks;
  const G = 236; // the floor
  const D = 17; // how much of a slice's cut face is seen
  const CUTS = [158, 201, 244]; // where the loaf is scored, and where it comes apart
  const END = 300;
  const crest = (x) => 98 - 0.0028 * (x - 196) ** 2;
  const n = (v) => Math.round(v * 100) / 100;
  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const mix = (a, b, t) => a + (b - a) * t;

  const REST = {
    x: 0,
    y: 0,
    sq: 0,
    g0: 0,
    g1: 0,
    g2: 0, // gaps between the slices
    l0: 0,
    l1: 0,
    l2: 0,
    l3: 0, // lift of each slice
    r0: 0,
    r1: 0,
    r2: 0,
    r3: 0, // tilt of each slice
    s0: 1,
    s1: 1,
    s2: 1, // how far each score is cut
    hx: 0,
    hy: 0,
    hr: 0,
    hs: 1,
    yaw: 0,
    pitch: 0,
    earL: 0,
    earR: 0,
    earLs: 1,
    earRs: 1,
    lid: 0.42,
    happy: 0,
    yawn: 0,
    fs: 1,
    fa: 1,
    tl: 1, // fs: forehead scores, fa: face, tl: tail length
    plx: 0,
    ply: 0,
    pl: 0,
    prx: 0,
    pry: 0,
    pr: 0, // paws: pl and pr bring them out
    ta: 0.25,
    tc: 0.35,
    tw: 0, // tail: lift, curl, wave
    crumbs: 0,
    glow: 0,
    bx: 0,
    by: 0,
    ball: 0,
    btilt: 0,
  };
  const INK = "#33190F";
  const TONE = {
    body: "#F2A050",
    bake: "#DB7F38",
    crust: "#B9602A",
    crumb: "#FFE9C4",
    glow: "#FFD9A0", // the light around the screen, seen from behind
    hole: "#F3CC92",
    ink: INK,
    shade: "#000",
    shadeA: 0.26,
    tongue: "#E8776B",
  };

  // eye, cut, shine and screen follow ink and crumb unless a colouring names its own.
  const toneOf = (tone) => {
    const c = { ...TONE, ...tone };
    return {
      ...c,
      eye: tone.eye ?? c.ink,
      cut: tone.cut ?? c.crumb,
      shine: tone.shine ?? c.crumb,
      screen: tone.screen ?? c.crumb,
    };
  };

  const near = (b, h) =>
    `C${n(b - D)} ${n(G - h * 0.66)} ${n(b - D * 0.8)} ${n(G - h)} ${n(b)} ${n(G - h)}`;
  const nearDown = (b, h) =>
    `C${n(b - D * 0.8)} ${n(G - h)} ${n(b - D)} ${n(G - h * 0.66)} ${n(b - D)} ${G}`;
  // The crest is a parabola, which one quadratic curve follows exactly.
  const along = (from, to) => {
    const m = (from + to) / 2;
    const c = 2 * crest(m) - (crest(from) + crest(to)) / 2;
    return `Q${n(m)} ${n(G - c)} ${n(to)} ${n(G - crest(to))}`;
  };
  const CAP = `M${CUTS[0] - D} ${G}H124Q100 ${G} 100 ${G - 24}C100 ${G - 68} ${CUTS[0] - 34} ${n(G - crest(CUTS[0]) + 7.2)} ${CUTS[0]} ${n(G - crest(CUTS[0]))}`;
  const edges = [null, ...CUTS, END];
  const face = (b, k = 1) => {
    const h = crest(b);
    const up = 3;
    const d = `M${b - D + 3} ${G}Q${b - D} ${G} ${b - D} ${G - 5}${near(b, h).replace(/^C/, "C")}C${n(b + D * 0.8)} ${n(G - h)} ${b + D} ${n(G - h * 0.66)} ${b + D} ${G - 8}Q${b + D} ${G - up} ${b + D - 4} ${G - up}Z`;
    return k === 1
      ? d
      : [
          d,
          `translate(${b} ${n(G - h * 0.47)}) scale(${k} ${k + 0.06}) translate(${-b} ${n(-(G - h * 0.5))})`,
        ];
  };

  function slice(i, p, c) {
    const right = edges[i + 1];
    const h = crest(right);
    let shell;
    let bake;
    if (i === 0) {
      shell = `${CAP}${nearDown(right, h)}Z`;
      bake = `M104 ${G - 52}C112 ${G - 78} ${right - 30} ${n(G - h + 6)} ${right} ${n(G - h)}C${right - 8} ${n(G - h)} ${right - 12} ${n(G - h * 0.92)} ${right - 14} ${n(G - h * 0.8)}C132 ${n(G - h * 0.76)} 116 ${G - 60} 104 ${G - 52}Z`;
    } else {
      const left = edges[i];
      const hl = crest(left);
      shell = `M${left - D} ${G}${near(left, hl)}${along(left, right)}${nearDown(right, h)}Z`;
      bake = `M${left - 14} ${n(G - hl * 0.8)}C${left - 12} ${n(G - hl * 0.92)} ${left - 8} ${n(G - hl)} ${left} ${n(G - hl)}${along(left, right)}C${right - 8} ${n(G - h)} ${right - 12} ${n(G - h * 0.92)} ${right - 14} ${n(G - h * 0.8)}Q${(left + right) / 2 - 14} ${n(G - crest((left + right) / 2) * 0.8)} ${left - 14} ${n(G - hl * 0.8)}Z`;
    }
    const gap = i < 3 ? p[`g${i}`] : 0;
    let out = "";
    if (i < 3 && (gap > 0.3 || Math.abs(p[`r${i}`] - p[`r${i + 1}`]) > 0.4)) {
      const [d, t] = face(right, 0.8);
      out += `<path d="${face(right)}" fill="${c.crust}"/><path d="${d}" transform="${t}" fill="${c.crumb}"/>`;
      const hy = G - h * 0.5;
      out += [
        [-3, -18, 2.6],
        [4, 2, 2],
        [-4, 20, 2.2],
      ]
        .map(
          ([x, y, r]) =>
            `<ellipse cx="${right + x}" cy="${n(hy + y)}" rx="${r * 0.7}" ry="${r}" fill="${c.hole}"/>`,
        )
        .join("");
    }
    // One hairline of the same colour closes the seam between two slices at rest.
    out += `<path d="${shell}" fill="${c.body}" stroke="${c.body}" stroke-width=".7"/><path d="${bake}" fill="${c.bake}" stroke="${c.bake}" stroke-width=".7"/>`;
    return out;
  }

  // The score belongs to the crust of the slice on its left and widens into the gap.
  function scoreOn(i, p, c) {
    const s = p[`s${i}`];
    const open = clamp(1 - p[`g${i}`] / 7);
    if (s < 0.02 || open < 0.02) return "";
    const b = CUTS[i];
    const h = crest(b);
    const [x1, y1, x2, y2] = [b - 1, G - h * 0.95, b - 19, G - h * 0.44];
    return `<path d="${score(x1, y1, mix(x1, x2, s), mix(y1, y2, s), 7.5 * open * Math.sqrt(s))}" fill="${c.cut}"/>`;
  }

  function tail(p, c, x, y, dir = -1) {
    let a = 178 - p.ta * 48;
    const pts = [[x, y]];
    for (let i = 0; i < 9; i++) {
      const last = pts[pts.length - 1];
      const r = (a * Math.PI) / 180;
      pts.push([last[0] - dir * Math.cos(r) * 10.5 * p.tl, last[1] - Math.sin(r) * 10.5 * p.tl]);
      a -= 3 + p.tc * 22 + Math.sin(p.tw - i * 0.6) * 7;
    }
    const path = (list) => {
      let d = `M${n(list[0][0])} ${n(list[0][1])}`;
      for (let i = 1; i < list.length - 1; i++) {
        const mx = (list[i][0] + list[i + 1][0]) / 2;
        const my = (list[i][1] + list[i + 1][1]) / 2;
        d += `Q${n(list[i][0])} ${n(list[i][1])} ${n(mx)} ${n(my)}`;
      }
      const e = list[list.length - 1];
      return `${d}L${n(e[0])} ${n(e[1])}`;
    };
    const s = `fill="none" stroke-width="17" stroke-linecap="round" stroke-linejoin="round"`;
    return `<path d="${path(pts)}" ${s} stroke="${c.body}"/><path d="${path(pts.slice(-4))}" ${s} stroke="${c.bake}"/>`;
  }

  const HEAD =
    "M19 85Q5 85 5 70C5 55 8.500 45 16 36.500C24 27 36 21.500 50 21.500S76 27 84 36.500C91.500 45 95 55 95 70Q95 85 81 85Z";
  const CAPTOP =
    "M10.500 45.500C12 42 14 39 16 36.500C24 27 36 21.500 50 21.500S76 27 84 36.500C86 39 88 42 89.500 45.500C80 39 66 36.500 50 36.500S20 39 10.500 45.500Z";
  const EAR = "M17 43L17.600 16.500Q18.800 9.500 25 13.300L43 25.500Q34 46 17 43Z";
  const EARIN = "M20.500 33L22.300 20.500Q22.800 18 25 19.300L33.500 25.300Q26 28 20.500 33Z";
  let uid = 0;

  // Drawn on the logo's own grid. yaw is an angle: 0 faces you, 180 has its back to you.
  function head(p, c) {
    const id = `h${uid++}`;
    const yaw = (p.yaw * Math.PI) / 180;
    const R = 47;
    const on = (deg) => {
      const a = yaw + (deg * Math.PI) / 180;
      return { x: 50 + R * Math.sin(a), k: Math.cos(a) };
    };
    const py = p.pitch * 7;
    const eyes = [-28, 28]
      .map((deg) => {
        const { x, k } = on(deg);
        if (k < 0.12) return "";
        const w = clamp(k * 1.12, 0, 1);
        const lid = clamp(p.lid);
        const y = 59 + py;
        let g;
        if (p.happy > 0.5)
          g = `<path d="M-7 3C-4.500 -5 4.500 -5 7 3" fill="none" stroke="${c.eye}" stroke-width="4.600" stroke-linecap="round"/>`;
        else if (lid > 0.86)
          g = `<path d="M-7 1C-4.200 7.200 4.200 7.200 7 1" fill="none" stroke="${c.eye}" stroke-width="4.600" stroke-linecap="round"/>`;
        else {
          const ry = 8.8;
          const rx = 7;
          const cut = -ry + 2 * ry * lid;
          const half = rx * Math.sqrt(Math.max(0, 1 - (cut / ry) ** 2));
          const shine = `<circle cx="2.300" cy="${n(Math.max(-3.4, cut + 3.4))}" r="2" fill="${c.shine}"/>`;
          g =
            lid < 0.08
              ? `<ellipse rx="${rx}" ry="${ry}" fill="${c.eye}"/>${shine}`
              : `<path d="M${n(-half + 1)} ${n(cut + 1)}A${rx - 1} ${ry - 1} 0 ${lid > 0.5 ? 0 : 1} 0 ${n(half - 1)} ${n(cut + 1)}Q0 ${n(cut - 0.6)} ${n(-half + 1)} ${n(cut + 1)}Z" fill="${c.eye}" stroke="${c.eye}" stroke-width="2.800" stroke-linejoin="round"/>${lid < 0.66 ? shine : ""}`;
        }
        return `<g transform="translate(${n(x)} ${n(y)}) scale(${n(w * p.fa)} ${n(p.fa)})">${g}</g>`;
      })
      .join("");
    const mid = on(0);
    let muzzle = "";
    if (mid.k > 0.05) {
      const w = clamp(mid.k * 1.1, 0, 1);
      const open = p.yawn;
      muzzle = `<g transform="translate(${n(mid.x)} ${n(py * 1.25 - open * 4)}) translate(0 65) scale(${n(w * p.fa)} ${n(p.fa)}) translate(-50 -65)">${
        open > 0.04
          ? `<ellipse cx="50" cy="${n(70 + open * 4)}" rx="${n(5 + open * 5)}" ry="${n(open * 11)}" fill="${c.ink}"/><ellipse cx="50" cy="${n(72 + open * 8)}" rx="${n(open * 6)}" ry="${n(open * 5)}" fill="${c.tongue}"/>`
          : ""
      }${nose(50, 63.5, 1, c.eye)}</g>`;
    }
    // From behind, the forehead scores slide over the crown and out of sight.
    const marks = [-15, 0, 15]
      .map((deg) => {
        const { x, k } = on(deg * 1.05);
        if (k < 0.1 || p.fs < 0.03) return "";
        const s = p.fs;
        const [x1, y1, x2, y2] = [x + 3 * k, 25.5 + Math.abs(deg) * 0.06, x - 3 * k, 43 + py * 0.5];
        return `<path d="${score(x1, y1, mix(x1, x2, s), mix(y1, y2, s), 5 * clamp(k * 1.1) * Math.sqrt(s))}" fill="${c.cut}"/>`;
      })
      .join("");
    const back = Math.cos(yaw) < 0;
    const shift = -Math.sin(yaw) * 3;
    const ear = (side, a, s) =>
      `<g transform="${side > 0 ? "translate(100 0) scale(-1 1)" : ""} translate(${n(side > 0 ? -shift : shift)} 0) translate(28 33) rotate(${n(a)}) scale(${n(clamp(s, 0.01, 1.4))}) translate(-28 -33)"><path d="${EAR}" fill="${c.bake}"/>${back ? "" : `<path d="${EARIN}" fill="${c.crust}"/>`}</g>`;
    return `<clipPath id="${id}"><path d="${HEAD}"/></clipPath>${ear(-1, p.earL, p.earLs)}${ear(1, p.earR, p.earRs)}<path d="${HEAD}" fill="${c.body}"/><path d="${CAPTOP}" fill="${c.bake}"/><g clip-path="url(#${id})">${marks}${muzzle}${eyes}</g>`;
  }

  const paw = (x, y, c, from) => {
    const arm = from
      ? `<path d="M${n(from[0])} ${n(from[1])}Q${n(mix(from[0], x, 0.45))} ${n(Math.min(from[1], y) - 1)} ${n(x)} ${n(y)}" fill="none" stroke="${c.bake}" stroke-width="19" stroke-linecap="round"/>`
      : "";
    return `${arm}<g transform="translate(${n(x)} ${n(y)})"><rect x="-15" y="-10" width="30" height="20" rx="10" fill="${c.crumb}"/><path d="M-3.500 9.500V4.500M4.500 9.500V4.500" stroke="${c.crust}" stroke-width="2.200" stroke-linecap="round"/></g>`;
  };

  const crumbs = (t, c, spots) =>
    t <= 0 || t >= 1
      ? ""
      : spots
          .map(([x, vx, vy, r], i) => {
            const T = t * 0.95;
            const y = Math.min(G - r, G - 20 - vy * T + 420 * T * T);
            return `<rect x="${n(x + vx * T - r)}" y="${n(y - r)}" width="${r * 2}" height="${r * 2}" rx="${r * 0.6}" transform="rotate(${n(t * 300 + i * 40)} ${n(x + vx * T)} ${n(y)})" fill="${i % 2 ? c.crumb : c.bake}" opacity="${n(clamp((1 - t) * 5))}"/>`;
          })
          .join("");

  function side(pose, tone = {}) {
    const p = { ...REST, ...pose };
    const c = toneOf(tone);
    // tone.parts may colour the tail, the four slices and the head one by one.
    const own = (i) => (tone.parts ? toneOf({ ...tone, ...tone.parts[i] }) : c);
    const sx = 1 + p.sq * 0.55;
    const sy = 1 - p.sq;
    const total = p.g0 + p.g1 + p.g2;
    const off = [0, p.g0, p.g0 + p.g1, total].map((v) => v - total / 2);
    const hs = 1.42 * p.hs;
    const hx = 316 + off[3] + p.hx;
    const chin = `<g transform="translate(${n(hx - 5)} ${n(G + p.hy - Math.abs(p.hr) * 0.95)}) rotate(${n(p.hr)}) scale(${n(hs)}) translate(-50 -85)"><path d="${HEAD}" fill="${c.crust}" opacity=".5"/></g>`;
    const parts = [0, 1, 2, 3]
      .map((i) => {
        const pivot = i === 0 ? 135 : (edges[i] + edges[i + 1]) / 2 - 8;
        return `<g transform="translate(${n(off[i])} ${n(-p[`l${i}`])}) rotate(${n(p[`r${i}`])} ${pivot} ${G})">${slice(i, p, own(i + 1))}${i < 3 ? scoreOn(i, p, own(i + 1)) : ""}</g>`;
      })
      .join("");
    // A score lies across the seam, so it is drawn again over the slice to its right while shut.
    const seams = [0, 1, 2]
      .filter((i) => p[`g${i}`] < 1.5 && Math.abs(p[`l${i}`] - p[`l${i + 1}`]) < 2)
      .map(
        (i) => `<g transform="translate(${n(off[i])} ${n(-p[`l${i}`])})">${scoreOn(i, p, c)}</g>`,
      )
      .join("");
    const shadowW = 118 * sx + total * 0.5 - p.y * 0.35;
    const pawY = G - 9;
    const L = p.pl > 0.02 ? paw(hx + 14 + p.plx, pawY + p.ply, own(5), [hx - 14, G - 16]) : "";
    const R = p.pr > 0.02 ? paw(hx + 24 + p.prx, pawY + p.pry, own(5), [hx + 6, G - 14]) : "";
    const ball =
      p.ball > 0.02
        ? `<g transform="translate(${n(p.bx)} ${n(G - 7 * p.ball - p.by)}) rotate(${n(p.bx * 6)}) scale(${n(p.ball)})"><rect x="-8" y="-7" width="16" height="14" rx="5" fill="${c.crumb}"/><circle cx="-2" cy="-1" r="1.800" fill="${c.hole}"/><circle cx="3.500" cy="2" r="1.300" fill="${c.hole}"/></g>`
        : "";
    // The chest fills the space under a lifted chin.
    const chestX = 300 + off[3] + p.hx * 0.5;
    const chest = `<path d="M${n(chestX - 30)} ${G}V${G - 44}H${n(chestX + 26)}Q${n(chestX + 48)} ${G - 40} ${n(chestX + 50)} ${G - 16}Q${n(chestX + 50)} ${G} ${n(chestX + 34)} ${G}Z" fill="${own(4).body}"/>`;
    const lift = Math.abs(p.hr) * 0.95;
    const headG = `<g transform="translate(${n(hx)} ${n(G + p.hy - lift)}) rotate(${n(p.hr)}) scale(${n(hs)}) translate(-50 -85)">${head(p, own(5))}</g>`;
    return `<g transform="translate(${n(p.x + 6)} 0)"><ellipse cx="${n(236 + p.hx * 0.3)}" cy="${G + 2}" rx="${n(Math.max(30, shadowW + 16))}" ry="${n(Math.max(2, 7 - p.y * 0.05))}" fill="${c.shade}" opacity="${n(c.shadeA * clamp(1 - p.y / 160, 0.35, 1))}"/>
<g transform="translate(236 ${n(G - p.y)}) scale(${n(sx)} ${n(sy)}) translate(-236 ${-G})">${tail(p, own(0), 114 + off[0], G - 13 - p.l0)}${parts}${seams}${p.hs < 0.99 ? "" : chest}${chin}${L}${R}${headG}</g>${ball}${crumbs(
      p.crumbs,
      c,
      [
        [150, -90, 150, 3],
        [176, 60, 190, 2.4],
        [214, -50, 210, 2.6],
        [226, 90, 160, 2],
        [262, 40, 200, 3],
        [128, -130, 110, 2.2],
      ],
    )}</g>`;
  }

  // From the row behind: the same cat, its back to us, watching the screen.
  function behind(pose, tone = {}) {
    const p = { ...REST, yaw: 180, ...pose };
    const c = toneOf(tone);
    const id = `g${uid++}`;
    const sx = 1 + p.sq * 0.55;
    const sy = 1 - p.sq;
    const lit = p.glow;
    const body = `M156 ${G}Q132 ${G} 132 ${G - 24}C132 ${G - 72} 178 ${G - 98} 240 ${G - 98}S348 ${G - 72} 348 ${G - 24}Q348 ${G} 324 ${G}Z`;
    const back = [-46, 0, 46]
      .map(
        (x) =>
          `<path d="${score(246 + x, G - 84 + Math.abs(x) * 0.22, 230 + x * 1.1, G - 26, 9)}" fill="${c.cut}"/>`,
      )
      .join("");
    return `<defs><radialGradient id="${id}" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="${c.glow}" stop-opacity="${n(0.55 * lit)}"/><stop offset="1" stop-color="${c.glow}" stop-opacity="0"/></radialGradient></defs>
<ellipse cx="240" cy="125" rx="240" ry="150" fill="url(#${id})"/>
<rect x="96" y="${n(22 + (1 - lit) * 4)}" width="288" height="162" rx="14" fill="${c.screen}" opacity="${n(0.08 + lit * 0.92)}"/>
<ellipse cx="240" cy="${G + 2}" rx="${n(126 * sx)}" ry="7" fill="#000" opacity=".3"/>
<g transform="translate(240 ${G}) scale(${n(sx)} ${n(sy)}) translate(-240 ${-G})">
${tail(p, c, 330, G - 11, 1)}
<g transform="translate(${n(240 + p.hx)} ${n(G - 80 + p.hy)}) rotate(${n(p.hr)}) scale(1.3) translate(-50 -85)">${head(p, c)}</g>
<path d="${body}" fill="${c.body}"/><path d="M140 ${G - 54}C158 ${G - 83} 196 ${G - 98} 240 ${G - 98}S322 ${G - 83} 340 ${G - 54}C318 ${G - 70} 282 ${G - 77} 240 ${G - 77}S162 ${G - 70} 140 ${G - 54}Z" fill="${c.bake}"/>
${back}</g>`;
  }

  window.LoafRig = { side, behind, REST, TONE, G, clamp, mix };
})();
