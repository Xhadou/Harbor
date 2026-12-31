// Writes the icon artwork to icon/: node docs/identity/v2/build-icons.mjs
import fs from "node:fs";
import vm from "node:vm";

const here = new URL("./", import.meta.url);
const box = { window: {} };
vm.createContext(box);
for (const file of ["marks.js", "icon.js"])
  vm.runInContext(fs.readFileSync(new URL(file, here), "utf8"), box);
const { draw, cat, ground, svg } = box.window.LoafIcon;

const out = new URL("icon/", here);
fs.mkdirSync(out, { recursive: true });
const files = { "ground.svg": svg(ground()) };
for (const name of ["white", "silver"]) {
  files[`${name}.svg`] = svg(draw(name));
  files[`${name}-32.svg`] = svg(draw(name, 1));
  files[`${name}-16.svg`] = svg(draw(name, 2));
  // Without the ground, for the systems that want the two as separate layers.
  files[`${name}-cat.svg`] = svg(cat(name));
}
for (const [name, text] of Object.entries(files)) fs.writeFileSync(new URL(name, out), text);
console.log(Object.keys(files).join(", "));

// ---- Android: the same drawings as vector drawables, and the lettering's two files for the README.
vm.runInContext(fs.readFileSync(new URL("letters.js", here), "utf8"), box);
vm.runInContext(fs.readFileSync(new URL("words.js", here), "utf8"), box);
const { LoafIcon, LoafMarks, LoafWords } = box.window;
const root = new URL("../../../", here);
const write = (path, text) => {
  const to = new URL(path, root);
  fs.mkdirSync(new URL("./", to), { recursive: true });
  fs.writeFileSync(to, text);
};

const argb = (hex) => `#FF${hex.slice(1)}`;
/** The few SVG elements the artwork uses, as a vector drawable's. */
const toVector = (markup, clip) => {
  let text = "";
  const open = [];
  for (const [tag] of markup.replace(/<defs>.*?<\/defs>/g, "").matchAll(/<[^>]+>/g)) {
    const of = (name) => new RegExp(`(?:^|\\s)${name}="([^"]*)"`).exec(tag)?.[1];
    if (tag === "</g>") text += "</group>".repeat(open.pop());
    else if (tag.startsWith("<g")) {
      const steps = [...(of("transform") ?? "").matchAll(/(translate|scale)\(([^)]*)\)/g)];
      for (const [, what, by] of steps) {
        const [x, y = what === "scale" ? x : 0] = by.split(/[ ,]+/).map(Number);
        const [a, b] = what === "scale" ? ["scaleX", "scaleY"] : ["translateX", "translateY"];
        text += `<group android:${a}="${x}" android:${b}="${y}">`;
      }
      if (of("clip-path")) text += `<group><clip-path android:pathData="${clip}" />`;
      open.push(steps.length + (of("clip-path") ? 1 : 0));
    } else if (tag.startsWith("<path")) {
      const fill = of("fill");
      const stroke = of("stroke");
      text += `<path android:pathData="${of("d")}"`;
      if (fill && fill !== "none") text += ` android:fillColor="${argb(fill)}"`;
      if (stroke)
        text += ` android:strokeColor="${argb(stroke)}" android:strokeWidth="${of("stroke-width")}" android:strokeLineCap="round" android:strokeLineJoin="round"`;
      text += " />";
    }
  }
  return text.replaceAll("><", ">\n<");
};
const vector = (w, h, vw, vh, inner) => `<?xml version="1.0" encoding="utf-8"?>
<!-- Written by docs/identity/v2/build-icons.mjs. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="${w}dp" android:height="${h}dp"
    android:viewportWidth="${vw}" android:viewportHeight="${vh}">
${inner}
</vector>
`;
const shade = (w, h) => `<path android:pathData="M0,0h${w}v${h}h-${w}z">
<aapt:attr name="android:fillColor">
<gradient android:type="linear" android:startX="0" android:startY="0" android:endX="0" android:endY="${h}" android:startColor="#FF1D1D21" android:endColor="#FF0B0B0D" />
</aapt:attr>
</path>`;
const catVector = (name) => toVector(cat(name), LoafMarks.DOME);

const phone = "android-tv/phone/src/main/res/";
const tv = "android-tv/app/src/main/res/";
for (const [name, folder] of [
  ["white", "drawable"],
  ["silver", "drawable-night"],
]) {
  const mark = vector(100, 100, 100, 100, `${shade(100, 100)}\n${catVector(name)}`);
  write(`${phone}${folder}/loaf_mark.xml`, mark);
  // The launcher shows the middle 72 of 108.
  const inner = `<group android:translateX="18" android:translateY="18" android:scaleX="0.72" android:scaleY="0.72">\n${catVector(name)}\n</group>`;
  write(`${phone}${folder}/ic_launcher_foreground.xml`, vector(108, 108, 108, 108, inner));
}
write(
  `${tv}drawable/loaf_mark.xml`,
  vector(100, 100, 100, 100, `${shade(100, 100)}\n${catVector("white")}`),
);

// One colour, for the icons a phone tints: what is dark in the face is a hole.
const n = (v) => +v.toFixed(3);
const eye = (x, y, r, w) => {
  const at = (t) => {
    const u = 1 - t;
    const p = [x - r, x - r * 0.6, x + r * 0.6, x + r];
    const q = [y, y + r * 0.9, y + r * 0.9, y];
    const b = [u ** 3, 3 * u * u * t, 3 * u * t * t, t ** 3];
    const d = [3 * u * u, 6 * u * t, 3 * t * t];
    const sum = (k, v) => k.reduce((s, c, i) => s + c * v[i], 0);
    const dx = sum(d, [p[1] - p[0], p[2] - p[1], p[3] - p[2]]);
    const dy = sum(d, [q[1] - q[0], q[2] - q[1], q[3] - q[2]]);
    const l = Math.hypot(dx, dy);
    return [sum(b, p), sum(b, q), ((-dy / l) * w) / 2, ((dx / l) * w) / 2];
  };
  const steps = Array.from({ length: 13 }, (_, i) => at(i / 12));
  const side = (s) => steps.map(([a, b, c, d]) => `${n(a + s * c)} ${n(b + s * d)}`);
  const half = `A${w / 2} ${w / 2} 0 0 `;
  const [over, under] = [side(-1), side(1).reverse()];
  return `M${over.join("L")}${half}1 ${under[0]}L${under.slice(1).join("L")}${half}1 ${over[0]}Z`;
};
const holes = [-13, 0, 13].map((x) => LoafMarks.score(47 + x, 46, 53 + x, 27, 5));
const nose = /d="([^"]*)"/.exec(LoafMarks.nose(50, 65.5, 1, "#000000"))[1];
const single = [LoafMarks.DOME, ...holes, eye(27.5, 62, 7, 4.6), eye(72.5, 62, 7, 4.6), nose].join(
  "",
);
const placed = (inner) =>
  `<group android:translateX="54" android:translateY="54" android:scaleX="0.504" android:scaleY="0.504">\n<group android:translateX="-50" android:translateY="-49">\n${inner}\n</group>\n</group>`;
write(
  `${phone}drawable/ic_launcher_monochrome.xml`,
  vector(
    108,
    108,
    108,
    108,
    placed(
      `<path android:fillType="evenOdd" android:fillColor="#FFFFFFFF" android:pathData="${single}" />`,
    ),
  ),
);
write(
  `${phone}drawable/ic_launcher_background.xml`,
  `<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <gradient android:angle="270" android:startColor="#1D1D21" android:endColor="#0B0B0D" />
</shape>
`,
);

// The TV's opening brings the cat in three parts: its head, its cuts, its face.
const coat = LoafIcon.COATS.white;
const parts = {
  head: `<g>${LoafMarks.fill(LoafMarks.DOME, coat.body)}<g clip-path="url(#c)">${LoafMarks.fill("M0 0H100V51Q84 38 50 37.500Q16 38 0 51Z", coat.bake)}</g></g>`,
  cuts: holes.map((d) => LoafMarks.fill(d, coat.cut)).join(""),
  face:
    LoafMarks.shut(27.5, 62, 7, 4.6, coat.ink) +
    LoafMarks.shut(72.5, 62, 7, 4.6, coat.ink) +
    LoafMarks.nose(50, 65.5, 1, coat.ink),
};
for (const [name, markup] of Object.entries(parts))
  write(
    `${tv}drawable/loaf_${name}.xml`,
    vector(100, 100, 100, 100, toVector(markup, LoafMarks.DOME)),
  );

// The TV's banner: the cat and the name, 320 by 180.
const word = LoafWords.scored({ body: coat.body, cut: "#121214" });
write(
  `${tv}drawable/banner.xml`,
  vector(
    160,
    90,
    320,
    180,
    `${shade(320, 180)}\n${toVector(`<g transform="translate(14 32) scale(1.16)">${cat("white")}</g><g transform="translate(133 116) scale(0.47)">${word.svg}</g>`, LoafMarks.DOME)}`,
  ),
);

for (const [name, body, cut] of [
  ["dark", "#F5F5F7", "#0D1117"],
  ["light", "#1D1D21", "#FFFFFF"],
]) {
  const w = LoafWords.scored({ body, cut });
  write(
    `docs/media/loaf-wordmark-${name}.svg`,
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-4 -110 ${w.w + 8} ${w.h + 8}" role="img" aria-label="Loaf">${w.svg}</svg>\n`,
  );
}
