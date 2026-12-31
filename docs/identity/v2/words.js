// Loaf: wordmarks. Each returns { w, h, svg } on its own grid; the baseline sits at y = 0.
(() => {
  const { score, fill } = window.LoafMarks;
  const at = (x, y, inner, s = 1) => `<g transform="translate(${x} ${y}) scale(${s})">${inner}</g>`;

  // Risen: soft serif letters; the o has grown ears and the L is scored like a crust.
  const risen = (c) => {
    const L = window.LoafLetters;
    const ears =
      fill("M9 -66L12 -108Q13.500 -116 20.500 -111L50 -86Z", c.body) +
      fill("M96 -66L93 -108Q91.500 -116 84.500 -111L55 -86Z", c.body);
    return {
      w: 390,
      h: 150,
      svg:
        at(-5, 0, fill(L.L.d, c.body)) +
        at(112, 0, ears + fill(L.o.d, c.body)) +
        at(215, 0, fill(L.a.d, c.body)) +
        at(315, 0, fill(L.f.d, c.body)),
    };
  };

  const o = "M16 0Q0 0 0 -17C0 -52 17 -72 45 -72C73 -72 90 -52 90 -17Q90 0 74 0Z";
  const a = "M16 0Q0 0 0 -17C0 -52 17 -72 46 -72H70Q85 -72 85 -57V-15Q85 0 70 0Z";
  const f =
    "M12 -15V-42H9Q0 -42 0 -51V-59Q0 -68 9 -68H12V-70C12 -94 25 -106 47 -106H53Q64 -106 64 -95V-88Q64 -77 54 -77Q46 -77 46 -69V-68H54Q63 -68 63 -59V-51Q63 -42 54 -42H46V-15Q46 0 31 0H27Q12 0 12 -15Z";
  const oEars = "M8 -44L11 -92Q12 -100 19 -96L38 -80H52L71 -96Q78 -100 79 -92L82 -44Z";
  // Scored: solid letters; every counter is one baker's cut.
  const oaf = (c, x) => [
    at(x, 0, fill(o, c.body) + fill(oEars, c.body) + fill(score(35, -13, 56, -58, 14), c.cut)),
    at(x + 98, 0, fill(a, c.body) + fill(score(31, -13, 52, -58, 14), c.cut)),
    at(x + 191, 0, fill(f, c.body)),
  ];
  const scored = (c) => {
    const letters = [
      fill(
        "M0 -91Q0 -106 15 -106H20Q35 -106 35 -91V-33H59Q74 -33 74 -18V-15Q74 0 59 0H15Q0 0 0 -15Z",
        c.body,
      ),
      ...oaf(c, 82),
    ];
    return { w: 336, h: 110, letters, svg: letters.join("") };
  };

  // Long L: the cat is the letter.
  const longL = (c) => {
    const cat = window.LoafMarks.list.find((m) => m.id === "longl").draw(c);
    const plain =
      at(150, 0, fill(o, c.body) + fill(score(35, -13, 56, -58, 14), c.cut)) +
      at(248, 0, fill(a, c.body) + fill(score(31, -13, 52, -58, 14), c.cut)) +
      at(341, 0, fill(f, c.body));
    return { w: 406, h: 134, svg: at(-20, -141.5, cat, 1.645) + plain };
  };
  window.LoafWords = { risen, scored, longL };
})();
