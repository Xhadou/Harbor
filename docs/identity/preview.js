const identities = [
  {
    name: "Loaf",
    style: "loaf",
    color: "#ffc186",
    text: "A cat tucked in for a long watch.",
    line: "Get comfy. Stay a while.",
    path: "M5 68Q5 29 43 29L49 29L58 17Q61 13 64 18L70 29L80 29L89 18Q93 14 94 21L95 57Q95 81 72 81H20Q5 81 5 68ZM54 46Q60 51 67 46Q67 56 60 56Q53 56 54 46ZM75 46Q82 51 88 46Q89 56 82 56Q75 56 75 46ZM15 66Q15 63 19 63H44Q52 63 52 71H19Q15 71 15 66Z",
  },
  {
    name: "Melt",
    style: "melt",
    color: "#ff8f82",
    text: "An M that melts into the sofa.",
    line: "Let the day melt away.",
    path: "M7 37C7 11 34 3 50 23C66 3 93 11 93 37V59C93 76 71 76 71 59V49C71 42 62 42 62 49V77C62 94 38 94 38 77V56C38 49 29 49 29 56V64C29 80 7 80 7 64Z",
  },
  {
    name: "Fawn",
    style: "fawn",
    color: "#efcd9a",
    text: "Wide ears and a nose in silhouette.",
    line: "Stay curious after dark.",
    path: "M42 39Q6 41 5 8Q40 8 42 39ZM58 39Q60 8 95 8Q94 41 58 39ZM21 52L50 45L79 52Q72 77 50 92Q28 77 21 52ZM41 71Q50 84 59 71Q50 67 41 71Z",
  },
  {
    name: "Idle",
    style: "idle",
    color: "#a8c8ff",
    text: "A pause button at rest.",
    line: "Your time, finally.",
    path: "M33 10A11 11 0 1 1 33 32A11 11 0 1 1 33 10ZM16 48Q19 39 29 39Q42 39 39 51L32 79Q30 89 18 89Q6 89 9 77ZM59 20Q62 10 73 10Q86 10 83 22L68 79Q66 89 54 89Q42 89 45 77Z",
  },
  {
    name: "Moss",
    style: "moss",
    color: "#bddb89",
    text: "A soft M growing out of the dark.",
    line: "Settle into another world.",
    path: "M5 68Q5 37 32 31Q49 27 51 43Q63 26 78 33Q95 40 95 69Q95 82 81 82H72Q68 82 68 77V62Q68 55 61 55Q55 55 55 62V77Q55 82 50 82H44Q39 82 39 77V65Q39 58 33 58Q27 58 27 65V77Q27 82 22 82H17Q5 82 5 68ZM48 27Q46 7 72 6Q70 26 48 27Z",
  },
  {
    name: "Paws",
    style: "paws",
    color: "#d3b4ff",
    text: "Two pause bars in a paw print.",
    line: "Pause here. Play anywhere.",
    path: "M20 68C20 57 36 40 50 40C64 40 80 57 80 68Q80 87 61 84Q50 81 39 84Q20 87 20 68ZM37 55H46V73H37ZM54 55H63V73H54ZM23 21C23 3 44 3 46 21C48 38 25 40 23 21ZM77 21C77 3 56 3 54 21C52 38 75 40 77 21ZM5 46C-1 29 17 23 24 39C31 55 12 63 5 46ZM95 46C101 29 83 23 76 39C69 55 88 63 95 46Z",
  },
  {
    name: "Moth",
    style: "moth",
    color: "#ffbd83",
    text: "Wings drawn to the glow of a screen.",
    line: "Lights down. Eyes up.",
    path: "M43 19A7 7 0 1 1 57 19A7 7 0 1 1 43 19ZM46 44C37 29 19 19 4 18C3 45 14 57 46 59ZM54 44C63 29 81 19 96 18C97 45 86 57 54 59ZM46 66L20 61C12 82 33 93 46 73ZM54 66L80 61C88 82 67 93 54 73Z",
  },
  {
    name: "Rilo",
    style: "rilo",
    color: "#ff8977",
    text: "A ribbon loops into a fast-moving R.",
    line: "Right back where you left off.",
    path: "M9 88L32 32H52L29 88ZM15 24L22 7H61C100 7 99 56 68 62L86 88H60L50 52L57 47C73 43 73 24 57 24Z",
  },
  {
    name: "Gloam",
    style: "gloam",
    color: "#c2afff",
    text: "A sliver of moon over the horizon.",
    line: "When the day fades, stories begin.",
    path: "M7 59A44 44 0 0 1 64 9Q31 48 87 59ZM62 29Q76 27 78 12Q80 27 94 29Q80 31 78 46Q76 31 62 29ZM9 66H91L82 77H18ZM26 84H74Q50 100 26 84Z",
  },
  {
    name: "Tuck",
    style: "tuck",
    color: "#f8d77a",
    text: "A folded corner saves your place.",
    line: "Settle in for the night.",
    path: "M11 28Q11 11 28 11H72Q89 11 89 28V39H57Q39 39 39 57V89H28Q11 89 11 72ZM48 88V59Q48 48 59 48H88Q86 58 75 69L69 75Q58 86 48 88Z",
  },
  {
    name: "Laze",
    style: "laze",
    color: "#a7e5b6",
    text: "A reclining L with room to stretch.",
    line: "Take the night off.",
    path: "M8 29C3 13 24 6 30 22L41 52Q45 64 57 64H82C98 64 98 86 82 86H52Q29 86 21 64ZM51 34A13 13 0 1 1 77 34A13 13 0 1 1 51 34Z",
  },
  {
    name: "Orlo",
    style: "orlo",
    color: "#92cfff",
    text: "An O caught mid-orbit.",
    line: "Everything you watch, together.",
    path: "M10 66A43 43 0 0 1 81 20L66 35A22 22 0 0 0 29 56ZM90 34A43 43 0 0 1 19 80L34 65A22 22 0 0 0 71 44ZM38 50A12 12 0 1 1 62 50A12 12 0 1 1 38 50Z",
  },
  {
    name: "Reelwing",
    style: "wing",
    color: "#ffab78",
    text: "A wing cut from three strips of film.",
    line: "Your next film is waiting.",
    path: "M4 26Q6 18 17 18H94L80 33Q76 38 66 38H24Q10 38 4 26ZM14 45H72L59 59Q55 64 46 64H34Q21 64 14 45ZM24 71H49L36 85Q32 89 29 83Z",
  },
  {
    name: "CineSail",
    style: "sail",
    color: "#a5d6fa",
    text: "A folded sail with a play button inside.",
    line: "Find your next story.",
    path: "M15 76Q42 46 52 8Q54 1 59 8Q84 36 89 65ZM53 34V59L72 52ZM11 83L89 72Q82 90 61 90H25Q17 90 11 83Z",
  },
  {
    name: "Harbor",
    style: "port",
    color: "#a3e3c8",
    text: "The familiar name with a new horizon.",
    line: "All your stories in one place.",
    path: "M8 57V48A42 42 0 0 1 92 48V57H75V48A25 25 0 0 0 25 48V57ZM34 57A16 16 0 1 1 66 57ZM8 65H92L81 77H19ZM27 84H73Q50 102 27 84Z",
  },
];
const browse = {
  "": ["Home", "Discover", "Movies", "Shows", "Watch", "Anime", "Live TV", "Sports", "Playlists"],
  Library: ["My Library", "Collections", "Downloads", "Calendar"],
  More: ["Catalogs", "Addons"],
};
const settings = {
  Settings: [
    "General",
    "Account",
    "Trackers",
    "Playback",
    "Languages",
    "Subtitles",
    "Sources",
    "Appearance",
    "Shortcuts",
    "Advanced",
    "More settings",
  ],
};
const deeper = {
  Playback: ["Video tuning", "Shaders", "Smooth motion", "Player layout"],
  Sources: ["P2P & servers", "Stream filters", "Plugins"],
  Appearance: ["Badges", "Award Icons"],
  System: ["Storage", "Data usage", "Webhooks", "Relay"],
  Help: ["Report a bug", "Licenses & attribution"],
};
const nested = Object.values(deeper).flat();
const main = document.querySelector("main"),
  nav = document.querySelector("nav"),
  input = document.querySelector("input");
const narrow = matchMedia("(max-width:720px)");
let monochrome = false;
const accent = (b) => (monochrome ? "#faf8f3" : b.color);
let choice = 0,
  place = "Home",
  mode = "",
  lastPage = "General";
const icon = (name, size = 19) =>
  `<svg aria-hidden="true" style="width:${size}px;height:${size}px" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">${window.glyphs[name].map((d) => `<path d="${d}"/>`).join("")}</svg>`;
const mark = (b) =>
  `<svg aria-hidden="true" viewBox="0 0 100 100" fill="currentColor" fill-rule="evenodd"><path d="${b.path}"/></svg>`;
const logo = (b) => `<span class="lockup ${b.style}">${mark(b)}${b.name}</span>`;
const title = (name) => (name === "Relay" ? identities[choice].name + " Relay" : name);
const button = (name, active = false, size = 19) =>
  `<button data-page="${name}" aria-label="${title(name)}" title="${title(name)}" aria-current="${active}">${icon(name, size)}<span>${title(name)}</span></button>`;
const groups = (data, row) =>
  Object.entries(data)
    .map(([label, list]) => (label ? `<h4>${label}</h4>` : "") + list.map(row).join(""))
    .join("");
function sidebar() {
  const query = input.value.trim().toLowerCase();
  const selected = nested.includes(mode) ? "More settings" : mode || place;
  const data = mode ? settings : browse;
  const pages = query
    ? [...Object.values(data).flat(), ...(mode ? nested : [])].filter((n) =>
        title(n).toLowerCase().includes(query),
      )
    : null;
  nav.innerHTML =
    groups(pages ? { "": pages } : data, (n) => button(n, n === selected)) ||
    "<small>No matching pages</small>";
  document.querySelector("footer").innerHTML = mode
    ? '<button data-action="close" aria-label="Close settings">' +
      icon("Back") +
      "<span>Close settings</span></button>"
    : '<button data-action="settings" aria-label="Settings">' +
      icon("General") +
      "<span>Settings</span></button>";
  input.placeholder = mode ? "Search settings" : "Find a destination";
}
const comparison = document.querySelector("dialog");
function compareMarks() {
  comparison.innerHTML = `<div class="row"><h2>Four letters</h2><div class="tools"><button data-action="mono" aria-pressed="${monochrome}"><span class="contrast"></span>Mono</button><button data-action="dismiss">Close</button></div></div>
  <div class="board">${identities
    .slice(0, 6)
    .map(
      (item, index) => `<button data-choice="${index}" style="--accent:${accent(item)}">
    ${logo(item)}<span class="sizes">${[48, 32, 16].map((size) => `<span class="tile" style="width:${size}px">${mark(item)}</span>`).join("")}</span>
    </button>`,
    )
    .join("")}</div>`;
  if (!comparison.open) comparison.showModal();
}

function render() {
  const b = identities[choice];
  document.body.style.setProperty("--accent", accent(b));
  document.querySelector("#brand").innerHTML = logo(b);
  sidebar();
  if (!mode) {
    main.innerHTML = `<section class="hero">
 <div class="row"><div class="lockup" style="font:inherit;letter-spacing:0;gap:9px">${icon(place)}${place}</div><button data-page="More settings">${icon("More settings")}More settings</button></div>
 <div>${logo(b)}<p>${b.line}</p></div><div></div></section>
 <section class="studies"><div class="row"><h2>Shortlist</h2><a href="loaf.html" style="color:var(--accent)">Loaf motion studies ↗</a><div class="tools"><button data-action="compare">Compare logos</button><button data-action="mono" aria-pressed="${monochrome}"><span class="contrast"></span>Mono</button><button data-action="sheet">${icon("Catalogs", 16)}All 41 icons</button></div></div>
 <div class="grid">${identities.map((item, i) => `${i === 6 ? '<h2 class="earlier">Second round</h2>' : i === 12 ? '<h2 class="earlier">First round</h2>' : ""}<button class="card" style="--accent:${accent(item)}" aria-pressed="${i === choice}" data-choice="${i}"><div class="tile">${mark(item)}</div><span class="lockup ${item.style}">${item.name}</span><small>${item.text}</small></button>`).join("")}</div>
 <small>Choose a name to compare marks. Explore the sidebar or open Settings to try the icons in context.</small></section>`;
    return;
  }
  const back = nested.includes(mode) ? "More settings" : "Identity studies";
  let content = "";
  if (mode === "More settings")
    content = Object.entries(deeper)
      .map(
        ([group, names]) =>
          `<h4>${group}</h4><div class="pages">${names.map((n) => `<button data-page="${n}">${icon(n)}${title(n)}${icon("Back", 14)}</button>`).join("")}</div>`,
      )
      .join("");
  else if (mode === "Icon sheet")
    content = [{ Browse: Object.values(browse).flat() }, settings, { "More settings": nested }]
      .map(
        (data) =>
          `<h4>${Object.keys(data)[0]}</h4><div class="sheet">${Object.values(data)
            .flat()
            .map((n) => button(n, false, 26))
            .join("")}</div>`,
      )
      .join("");
  else
    content = `<small>Sidebar, settings row and enlarged detail</small><div class="sample">${[18, 24, 64].map((s) => icon(mode, s)).join("")}</div><small>Navigation preview only. Your settings stay unchanged.</small>`;
  main.innerHTML = `<section class="page"><div class="row"><button data-action="back">${icon("Back")}${back}</button><button data-action="sheet">${icon("Catalogs", 16)}All 41 icons</button></div><h1>${title(mode)}</h1>${content}</section>`;
}
function go(page) {
  if (Object.values(browse).flat().includes(page)) {
    place = page;
    mode = "";
  } else {
    mode = page;
    if (page && page !== "Icon sheet") lastPage = page;
  }
  input.value = "";
  if (narrow.matches) document.body.classList.add("compact");
  render();
  main.scrollTop = 0;
}
function back() {
  go(nested.includes(mode) ? "More settings" : "");
}
document.querySelector("#search").insertAdjacentHTML("afterbegin", icon("Search", 16));
document.querySelector("#collapse").innerHTML = icon("Sidebar");
document.querySelector("#collapse").onclick = () => document.body.classList.toggle("compact");
document.addEventListener("click", (event) => {
  const target = event.target.closest("button");
  if (!target) return;
  const { choice: index, page, action } = target.dataset;
  if (action === "compare") compareMarks();
  if (action === "dismiss") comparison.close();
  if (index !== undefined) {
    comparison.close();
    choice = Number(index);
    render();
    main.scrollTop = 0;
    main.querySelector(".card[aria-pressed=true]").focus({ preventScroll: true });
  }
  if (action === "mono") {
    monochrome = !monochrome;
    render();
    if (comparison.open) compareMarks();
    (comparison.open ? comparison : main)
      .querySelector('[data-action="mono"]')
      .focus({ preventScroll: true });
  }
  if (page) go(page);
  if (action === "settings") go(lastPage);
  if (action === "sheet") go("Icon sheet");
  if (action === "back") back();
  if (action === "close") go("");
});
input.oninput = sidebar;
document.onkeydown = (e) => {
  if (comparison.open) return;
  if (e.key === "Escape") {
    if (input.value) {
      input.value = "";
      sidebar();
    } else if (mode) back();
  }
  if (e.key === "Enter" && document.activeElement === input) nav.querySelector("button")?.click();
};
document.body.classList.toggle("compact", narrow.matches);
render();
