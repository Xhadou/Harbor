// Loaf: the cat takes the light of the film. pick() reads a colour from a poster's pixels,
// coat() makes a full colouring from it. Everything is OKLab, so equal numbers look equally bright.
(() => {
  const RAD = Math.PI / 180;
  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const step = (a, b, v) => {
    const t = clamp((v - a) / (b - a));
    return t * t * (3 - 2 * t);
  };
  const lab = (l, c, h) => [l, c * Math.cos(h * RAD), c * Math.sin(h * RAD)];
  const blend = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
  const apart = (a, b) => Math.abs(((a - b + 540) % 360) - 180);

  const linear = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
  const fromRgb = (r, g, b) => {
    const [R, G, B] = [r, g, b].map((v) => linear(v / 255));
    const l = Math.cbrt(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B);
    const m = Math.cbrt(0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B);
    const s = Math.cbrt(0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B);
    return [
      0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
    ];
  };

  // The colour people would name in a small copy of the poster (24 pixels wide is plenty): the
  // vivid one rather than the one that covers most of it, hence the power on chroma.
  // Skin and old paper are in nearly every poster, so they only win when little else is there.
  const BINS = 36;
  function pick(rgba) {
    const bins = new Float64Array(BINS);
    const seen = [];
    let strength = 0;
    for (let i = 0; i < rgba.length; i += 4) {
      const [l, a, b] = fromRgb(rgba[i], rgba[i + 1], rgba[i + 2]);
      const c = Math.hypot(a, b);
      const h = (Math.atan2(b, a) / RAD + 360) % 360;
      strength += c;
      const skin = apart(h, 52) < 18 && c < 0.13 ? 0.45 : 1;
      const w = c ** 1.5 * step(0.12, 0.3, l) * (1 - step(0.9, 1, l)) * skin;
      bins[Math.floor((h / 360) * BINS) % BINS] += w;
      seen.push([h, w]);
    }
    const sum = (i) =>
      [-2, -1, 0, 1, 2].reduce(
        (s, d) => s + bins[(i + d + BINS) % BINS] * (1 - Math.abs(d) / 3),
        0,
      );
    let best = 0;
    for (let i = 1; i < BINS; i++) if (sum(i) > sum(best)) best = i;
    const peak = ((best + 0.5) / BINS) * 360;
    let x = 0;
    let y = 0;
    for (const [h, w] of seen)
      if (apart(h, peak) < 30) {
        x += w * Math.cos(h * RAD);
        y += w * Math.sin(h * RAD);
      }
    const mean = strength / (rgba.length / 4);
    return { h: (Math.atan2(y, x) / RAD + 360) % 360, k: step(0.008, 0.03, mean) };
  }

  // Not every hue makes a good coat at the same brightness: red has to be deep or it turns to
  // skin, yellow has to be bright or it turns to mud. [hue, lightness, chroma] of the body.
  const COAT = [
    [25, 0.505, 0.128],
    [55, 0.61, 0.082],
    [85, 0.69, 0.085],
    [115, 0.65, 0.078],
    [150, 0.6, 0.066],
    [200, 0.6, 0.06],
    [260, 0.585, 0.076],
    [305, 0.57, 0.078],
    [350, 0.535, 0.105],
  ];
  const bodyAt = (h) => {
    const n = COAT.length;
    for (let i = 0; i < n; i++) {
      const [h0, l0, c0] = COAT[i];
      const [h1, l1, c1] = COAT[(i + 1) % n];
      const span = (h1 - h0 + 360) % 360;
      const into = (h - h0 + 360) % 360;
      if (into < span) {
        const t = into / span;
        return [l0 + (l1 - l0) * t, c0 + (c1 - c0) * t];
      }
    }
    return COAT[0].slice(1);
  };

  // k is how much colour the film has: 1 is a full coat, 0 is silver.
  function coat({ h, k }) {
    const [l, c] = bodyAt(h);
    const of = (dl, dc, silver) => blend([silver, 0, -0.004], lab(l + dl, c * dc, h), k);
    const pale = (light, chroma) => blend([light, 0, -0.002], lab(light, chroma, h), k);
    const body = of(0, 1, 0.66);
    return {
      body,
      bake: of(-0.15, 1.02, 0.49),
      crust: of(-0.29, 0.72, 0.32),
      crumb: pale(0.94, 0.028),
      hole: pale(0.81, 0.04),
      ink: pale(0.16, 0.024),
      tongue: blend(lab(0.64, 0.1, 25), body, 0.3),
      shade: body,
      screen: pale(0.93, 0.045),
      glow: pale(0.72, 0.1),
      room: pale(0.36, 0.062),
    };
  }
  const SILVER = coat({ h: 285, k: 0 });

  // Between two films the mix runs straight across, so no colour turns up that is in neither.
  const between = (a, b, t) =>
    Object.fromEntries(Object.keys(a).map((key) => [key, blend(a[key], b[key], t)]));
  const css = ([l, a, b]) => `oklab(${l.toFixed(4)} ${a.toFixed(4)} ${b.toFixed(4)})`;
  const tone = (c, shadeA = 0.1) => ({
    ...Object.fromEntries(Object.entries(c).map(([key, v]) => [key, css(v)])),
    shadeA,
  });

  window.LoafLit = { pick, coat, between, tone, css, SILVER };
})();
