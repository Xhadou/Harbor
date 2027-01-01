const face = `<g class="gaze">
<g class="eyes ink"><ellipse cx="-18" cy="-3" rx="4.4" ry="6.3"/><ellipse cx="18" cy="-3" rx="4.4" ry="6.3"/></g>
<path class="ink" d="M-4 0Q0 -2 4 0Q4 4 0 5Q-4 4 -4 0"/>
<path class="line" style="stroke-width:2.7" d="M-8 7Q-4 11 0 5Q4 11 8 7"/></g>`;
const kitten = `<g class="cat">
<path class="ear" d="M-41 -4L-40 -42Q-39 -49 -32 -44L-8 -24Z"/>
<path d="M41 -4L40 -42Q39 -49 32 -44L8 -24Z"/>
<path d="M-42 3C-42 -23 -24 -31 0 -31S42 -23 42 3Q42 37 0 37T-42 3"/>
${face}</g>`;
const paws = [-1, 1]
  .map(
    (side, i) =>
      `<g transform="translate(${side * 31} 0)"><g class="paw" style="--delay:${i * 0.16}s"><rect x="-12" y="-9" width="24" height="20" rx="10" class="cream" stroke="var(--ink)" stroke-width="3"/><path class="line" style="stroke-width:2.4" d="M-4 9v-5M4 9v-5"/></g></g>`,
  )
  .join("");
const crumbs = [-1, 1]
  .map((side) =>
    [0, 1, 2]
      .map(
        (i) =>
          `<rect class="crumb" x="${150 + side * (89 + i * 6)}" y="${123 + i * 6}" width="${6 - i}" height="${6 - i}" rx="2" style="--delay:${0.1 * i}s;--x:${side * (10 + i * 3)}px;--end:${side * (19 + i * 3)}px"/>`,
      )
      .join(""),
  )
  .join("");
// The cat and its paws stay separate from every bread slice.
const bakery = `<g transform="translate(150 76)">${kitten}</g>
<g class="crust" stroke="var(--ink)" stroke-width="3.5" stroke-linejoin="round">
${Array.from(
  { length: 5 },
  (
    _,
    i,
  ) => `<g class="slice" style="--x:${(i - 2) * 9}px;--tilt:${(i - 2) * 4}deg;--delay:${i * 0.085}s">
<path d="${["M103 93Q65 94 58 132Q55 152 76 152H86Z", "M103 93L86 152H122L140 91Z", "M140 91L122 152H158L176 91Z", "M176 91L158 152H194L211 96Q200 91 176 91Z", "M211 96L194 152H226Q246 152 241 132Q237 107 211 96Z"][i]}"/>
<path fill="var(--bread)" stroke="none" d="${["M96 99Q66 104 64 132Q63 141 71 141H84Z", "M107 99L95 141H119L132 97Z", "M144 97L131 141H155L168 97Z", "M180 97L167 141H191L204 100Z", "M215 104L204 141H226Q238 141 233 128Q230 114 215 104Z"][i]}"/></g>`,
).join("")}
</g>
<g class="whole">
<path class="crust" stroke="var(--ink)" stroke-width="3.5" d="M58 132Q65 91 120 91H176Q230 91 241 132Q246 152 226 152H76Q55 152 58 132Z"/>
<path d="M64 132Q73 97 120 97H176Q225 97 234 132Q236 141 226 141H72Q62 141 64 132Z"/>
${[103, 140, 176, 211].map((x, i) => `<path class="score line" style="--delay:${i * 0.14}s" d="M${x} 97l-16 54"/>`).join("")}</g><g transform="translate(150 94)">${paws}</g>${crumbs}`;
const sidekick = `<g transform="translate(223 102)">
<path class="tail" fill="none" stroke="var(--bread)" stroke-width="14" stroke-linecap="round" d="M13 41Q60 42 50 9Q45 -2 37 6"/>
<rect x="-34" y="-13" width="68" height="65" rx="25"/>
<g transform="translate(0 -12) scale(.89)">${kitten}</g>
<g transform="translate(-7 45) scale(.7)">${paws}</g></g>
${[0, 1, 2, 3]
  .map(
    (
      i,
    ) => `<g transform="translate(${40 + i * 26} 0)"><g class="slice" style="--delay:${i * 0.09}s;--x:${(i - 3) * 9}px;--tilt:${(i - 3) * 4}deg">
<path class="crust" stroke="var(--ink)" stroke-width="4" d="M0 141V109C-11 92 -2 74 20 74H47Q73 76 65 108V142Q65 155 52 155H13Q0 155 0 141Z"/>
<path class="cream" d="M8 139V106C-2 89 9 82 23 82S49 89 39 106V139Q39 146 31 146H16Q8 146 8 139Z"/>
<path fill="var(--bread)" d="M19 95a3 3 0 1 0 1 0M30 115a2 2 0 1 0 1 0M16 129a2 2 0 1 0 1 0"/></g></g>`,
  )
  .join("")}`;
const fan = `<g transform="translate(150 98)">
${[-2, 2, -1, 1]
  .map(
    (i, n) => `<g class="stack" style="--x:${i * 18}px;--tilt:${i * 17}deg;--delay:${n * 0.065}s">
<path fill="${n < 2 ? "var(--crust)" : "var(--bread)"}" stroke="var(--ink)" stroke-width="4" d="M-46 31V-14C-68 -55 -26 -65 0 -65S68 -55 46 -14V31Q46 53 24 53H-24Q-46 53 -46 31Z"/>
</g>`,
  )
  .join("")}
<path class="cream" stroke="var(--ink)" stroke-width="4" d="M-46 31V-14C-68 -55 -26 -65 0 -65S68 -55 46 -14V31Q46 53 24 53H-24Q-46 53 -46 31Z"/>
<g transform="translate(0 2) scale(.88)">${kitten}</g>
<g transform="translate(0 38) scale(.85)">${paws}</g></g>${crumbs}`;
const marks = [
  `<path d="M19 52L20 13Q20 8 25 11L39 20Q50 17 61 20L75 11Q80 8 80 13L81 52Z"/>
<g transform="translate(50 38) scale(.79)">${face}</g>
<path d="M32 57Q8 57 5 79Q4 87 13 87H22ZM39 57L29 87H46L56 57ZM63 57L53 87H70L80 59Q77 57 70 57ZM86 62L77 87H88Q105 87 86 62Z"/>`,
  `<path d="M5 72Q5 34 40 34H45L57 16Q60 12 64 17L72 28H79L90 17Q95 13 95 21V60Q95 83 71 83H16Q5 83 5 72Z"/>
<path class="line" style="stroke-width:6" d="M27 41L20 56M46 37L38 56M20 72H48"/>
<g transform="translate(72 53) scale(.72)">${face}</g>`,
  `<path d="M14 44C-8 12 28 6 50 6S108 12 86 44V78Q86 92 73 92H27Q14 92 14 78Z"/>
<path class="ink" d="M27 32Q27 27 32 30L42 37H58L68 30Q73 27 73 32V57Q73 75 50 75T27 57Z"/>
<g transform="translate(50 55) scale(.66)" style="--ink:#ffc283">${face}</g>`,
];
const badge = (i, size) =>
  `<svg width="${size}" height="${size}" viewBox="0 0 100 100" aria-hidden="true"><g transform="translate(9 9) scale(.82)">${marks[i]}</g></svg>`;

const main = document.querySelector("main");
main.innerHTML = [
  ["The baker", bakery],
  ["Sidekick", sidekick],
  ["Toast fan", fan],
]
  .map(
    ([name, art], i) => `<article>
<button aria-pressed="false" data-scene="${i}"><span>0${i + 1}　${name}</span><span aria-hidden="true">↗</span></button>
<svg class="scene" viewBox="0 0 300 180" aria-hidden="true"><ellipse cx="150" cy="157" rx="100" ry="5" fill="#000" opacity=".21"/>${art}</svg>
<div class="badges">${badge(i, 144)}<div>${badge(i, 48)}${badge(i, 32)}${badge(i, 16)}</div></div><div class="word">Loaf</div><p class="status">Loafing…</p><p class="detail"></p></article>`,
  )
  .join("");
const scenes = [...main.children];
function select(index) {
  main.classList.toggle("single", index !== -1);
  scenes.forEach((scene, i) => {
    scene.hidden = index !== -1 && index !== i;
    const button = scene.querySelector("button");
    button.setAttribute("aria-pressed", i === index);
    button.lastChild.textContent = i === index ? "↙" : "↗";
  });
}
scenes.forEach(
  (scene, i) =>
    (scene.querySelector("button").onclick = () =>
      select(main.classList.contains("single") ? -1 : i)),
);
document.querySelector("#all").onclick = () => select(-1);
const contexts = document.querySelectorAll("nav button");
contexts.forEach(
  (button) =>
    (button.onclick = () => {
      const state = button.dataset.state;
      document.body.dataset.state = state;
      contexts.forEach((item) => item.setAttribute("aria-pressed", item === button));
      document
        .querySelectorAll(".detail")
        .forEach(
          (item) =>
            (item.textContent =
              state === "player" ? "Buffering · 12 MB of 20 MB" : "Syncing your library"),
        );
    }),
);
const pause = document.querySelector("#pause");
pause.onclick = () => {
  pause.textContent = document.body.classList.toggle("paused") ? "Resume" : "Pause";
};
document.querySelector("#restart").onclick = () => {
  document.body.classList.remove("paused");
  pause.textContent = "Pause";
  main.getAnimations({ subtree: true }).forEach((animation) => (animation.currentTime = 0));
};
