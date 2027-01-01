const header = `<div class="status" aria-hidden="true">9:41<svg viewBox="0 0 80 16" fill="currentColor"><rect x="0" y="10" width="3.4" height="4" rx="1"/><rect x="5" y="7" width="3.4" height="7" rx="1"/><rect x="10" y="4" width="3.4" height="10" rx="1"/><rect x="15" y="1" width="3.4" height="13" rx="1"/><path d="M24 5Q33 -3 42 5L40 7Q33 1 26 7ZM27 8Q33 3 39 8L37 10Q33 7 29 10ZM30.5 11.5Q33 9 35.5 11.5L33 14Z"/><rect x="48" y="1.5" width="26" height="13" rx="4" fill="none" stroke="currentColor" opacity=".45"/><rect x="50" y="3.4" width="22" height="9.2" rx="2.5"/><path d="M76 6Q80 8 76 10Z"/></svg></div>`;
const profiles = [
  ["Sam", "cat_04"],
  ["Alex", "cat_02"],
  ["Mika", "misc_05"],
  ["Noah", "cat_01"],
  ["Add profile", null],
];
const lock =
  '<span class="lock" aria-label="PIN required"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M6 10V7a6 6 0 0 1 12 0v3h-2.5V7a3.5 3.5 0 0 0-7 0v3Z"/><rect x="4" y="9" width="16" height="13" rx="3.6"/></svg></span>';
const rowLock =
  '<span class="lock" aria-label="PIN required"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><path d="M7.5 10V7a4.5 4.5 0 0 1 9 0v3"/><rect x="5" y="10" width="14" height="11" rx="3"/></svg></span>';
const plus =
  '<svg class="plus" viewBox="0 0 24 24" stroke="currentColor" stroke-linecap="round"><path d="M12 4v16M4 12h16"/></svg>';
const arrow =
  '<svg class="arrow" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 6l6 6-6 6"/></svg>';
const options = [
  ["open", "Opening"],
  ["grid", "01　Grid"],
  ["focus", "02　Spotlight"],
  ["rows", "03　List"],
];
const main = document.querySelector("main");
main.innerHTML = options
  .map(([key, title]) => {
    const items = profiles
      .map(
        ([name, photo], i) =>
          `<button class="person ${photo ? "" : "add"}" data-id="${i}"><span class="face">${photo ? `<img alt="" src="../../public/avatars/harbor_${photo}.webp">` : plus}${!i && key !== "rows" ? lock : ""}</span><span class="name">${name}</span>${!i && key === "rows" ? rowLock : photo ? arrow : ""}</button>`,
      )
      .join("");
    return `<figure data-id="${key}"><div class="screen ${key}">${header}${key === "open" ? '<button id="launch" aria-label="Preview opening"><img src="../media/loaf-wordmark-dark.svg" alt="Loaf"></button>' : `<div class="wash"></div><div class="content"><h1>Who’s watching?</h1><div class="group">${items}</div></div>`}</div><figcaption>${title}</figcaption></figure>`;
  })
  .join("");
function show(view) {
  document.querySelector(".peek")?.remove();
  for (const item of document.querySelectorAll("figure")) {
    item.hidden = view !== "all" && item.dataset.id !== view;
    item.classList.toggle("reveal", !item.hidden && view !== "all");
  }
  for (const item of document.querySelectorAll("[data-view]"))
    item.setAttribute("aria-pressed", item.dataset.view === view);
  main.style.display = view === "all" ? "" : "flex";
  window.scrollTo(0, 0);
}

document.querySelector("#launch").onclick = () => show("rows");
show("rows");
for (const item of document.querySelectorAll("[data-view]"))
  item.onclick = () => show(item.dataset.view);
for (const item of document.querySelectorAll(".person"))
  item.onclick = () => {
    const id = Number(item.dataset.id);
    const panel = document.createElement("div");
    panel.className = "peek reveal";
    panel.innerHTML = `${item.querySelector("img")?.outerHTML ?? plus}<h1>${id === 0 ? "Enter PIN" : profiles[id][0]}</h1><button>Back</button>`;
    item.closest(".screen").append(panel);
    panel.querySelector("button").onclick = () => {
      panel.remove();
      item.focus();
    };
    panel.querySelector("button").focus();
  };
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") {
    const back = document.querySelector(".peek button");
    if (back) back.click();
    else show("all");
  }
});
