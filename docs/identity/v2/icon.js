// Loaf: the app icon, final artwork. White in light mode, Silver in dark mode, White wherever a
// system knows only one icon. draw(name, small) fills a 100 x 100 square; the system rounds it.
// small: 0 is the full drawing, 1 is for 32 px and below, 2 is for 16 px.
(() => {
  const { DOME, score, shut, nose, fill } = window.LoafMarks;
  const COATS = {
    white: { body: "#F5F5F7", bake: "#C9C9CE", cut: "#0B0B0D", ink: "#0B0B0D" },
    // The silver of the cat before a film gives it colour (LoafLit.SILVER), as plain hex.
    silver: { body: "#919295", bake: "#5F6063", cut: "#EAEBEC", ink: "#0D0D0E" },
  };
  const GROUND = ["#1D1D21", "#0B0B0D"];
  const CAP = "M0 0H100V51Q84 38 50 37.500Q16 38 0 51Z";
  let id = 0;

  const ground = () => {
    const n = id++;
    return `<defs><linearGradient id="ground${n}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${GROUND[0]}"/><stop offset="1" stop-color="${GROUND[1]}"/></linearGradient></defs><rect width="100" height="100" fill="url(#ground${n})"/>`;
  };
  const cat = (name, small = 0) => {
    const c = COATS[name];
    const n = id++;
    const cuts = (small ? [-15, 0, 15] : [-13, 0, 13])
      .map((x) =>
        fill(score(47 + x, small ? 50 : 46, 53 + x, small ? 25 : 27, small ? 7 : 5), c.cut),
      )
      .join("");
    const [x, y, r, w] =
      small === 2 ? [29, 56, 10, 9] : small ? [27.5, 62, 8, 7] : [27.5, 62, 7, 4.6];
    const face = shut(x, y, r, w, c.ink) + shut(100 - x, y, r, w, c.ink);
    return `<g transform="translate(50 50) scale(${small ? 0.8 : 0.7}) translate(-50 -49)"><defs><clipPath id="head${n}"><path d="${DOME}"/></clipPath></defs>${fill(DOME, c.body)}<g clip-path="url(#head${n})">${fill(CAP, c.bake)}</g>${small === 2 ? "" : cuts}${face}${small ? "" : nose(50, 65.5, 1, c.ink)}</g>`;
  };
  const draw = (name, small = 0) => ground() + cat(name, small);
  const svg = (inner) =>
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="1024" height="1024">${inner}</svg>\n`;

  window.LoafIcon = { draw, cat, ground, svg, COATS };
})();
