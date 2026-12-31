(() => {
  const $ = (q) => document.querySelector(q);
  const { list } = window.LoafMarks;
  const { scenes, draw, small, poseAt, at } = window.LoafScenes;
  const words = window.LoafWords;
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;

  const GROUNDS = {
    Toast: {
      bg: "#F2A050",
      body: "#33190F",
      cut: "#F2A050",
      ink: "#F2A050",
      crumb: "#FFE9C4",
      inkOnCrumb: "#33190F",
    },
    Night: { bg: "#33190F", body: "#F2A050", cut: "#FFE9C4", ink: "#33190F", crumb: "#FFE9C4" },
    Buttercream: {
      bg: "#FFF1D8",
      body: "#DB7F38",
      cut: "#FFF1D8",
      ink: "#33190F",
      crumb: "#FFE9C4",
    },
    Black: {
      bg: "#000000",
      body: "#FFFFFF",
      cut: "#000000",
      ink: "#000000",
      crumb: "#000000",
      inkOnCrumb: "#FFFFFF",
    },
    White: {
      bg: "#FFFFFF",
      body: "#000000",
      cut: "#FFFFFF",
      ink: "#FFFFFF",
      crumb: "#FFFFFF",
      inkOnCrumb: "#000000",
    },
  };
  const ABOUT = {
    crown: [
      "Three cuts across a sleeping tabby’s forehead, on a body shaped like a tin loaf.",
      "The same face as the mascot. At 16 px it keeps only the eyes, and stays a cat.",
    ],
    sliced: [
      "The side view, already cut. The first two slices are its back.",
      "Says bread fastest. At 16 px the slices turn into stripes.",
    ],
    backrow: [
      "Seen from the row behind, watching the film. No face at all.",
      "The most cinematic, and the least friendly to a newcomer.",
    ],
    longl: [
      "Tail up, body along the floor: a cat that is also an L.",
      "The smartest shape. It gets crowded in a small icon.",
    ],
    heel: [
      "The last slice of the loaf, with its corners pulled into ears.",
      "Very cute, but closest to other cat-bread drawings.",
    ],
  };
  let ground = "Toast";
  let mark = list[0];

  const cutFor = (size) => (!size || size > 32 ? 0 : size > 20 ? 1 : 2);
  const markSvg = (m, c, size, motion) =>
    `<svg ${size ? `width="${size}" height="${size}"` : ""} viewBox="0 0 100 100" aria-hidden="true">${m.draw(c, cutFor(size), motion)}</svg>`;
  const appIcon = (size, r = 0.225, m = mark) => {
    const c = GROUNDS[ground];
    const k = size <= 20 ? 0.88 : 0.76;
    return `<span class="icon" style="width:${size}px;height:${size}px;border-radius:${size * r}px;background:${c.bg}"><svg width="${size}" height="${size}" viewBox="0 0 100 100" aria-hidden="true"><g transform="translate(50 50) scale(${k}) translate(-50 -50)">${m.draw(c, cutFor(size))}</g></svg></span>`;
  };
  const wordSvg = (name, c) => {
    const r = words[name](c);
    return `<svg viewBox="-4 ${-r.h - 4} ${r.w + 8} ${r.h + 10}" role="img" aria-label="Loaf">${r.svg}</svg>`;
  };

  // Each mark performs once when it is woken.
  const awake = new Map();
  const wake = (id) => !still && !awake.has(id) && awake.set(id, performance.now());
  const motionOf = (t) => {
    const swing =
      Math.sin(t * 5.2) * Math.min(1, t * 3) * Math.max(0, Math.min(1, (2.4 - t) * 1.6));
    const open = at(
      [
        [0.05, 0],
        [0.4, 1.25, "o"],
        [0.6, 1],
        [1.7, 1],
        [1.95, 0, "i"],
        [2.05, 0.16, "o"],
        [2.2, 0],
      ],
      t,
    );
    return {
      tail: Math.max(-0.35, swing),
      open,
      hop: at(
        [
          [0.5, 0],
          [0.7, 1, "o"],
          [0.9, 0, "i"],
        ],
        t,
      ),
      peek: t > 0.75 && t < 1.6 ? 1 : 0,
    };
  };
  function squash(t) {
    const s = at(
      [
        [0, 0],
        [0.14, 0.07, "o"],
        [0.34, -0.04],
        [0.5, 0],
        [1.95, 0],
        [2.02, 0.06, "o"],
        [2.25, 0],
      ],
      t,
    );
    return `translate(0 88) scale(${1 + s * 0.6} ${1 - s}) translate(0 -88)`;
  }

  function renderMarks() {
    const c = GROUNDS[ground];
    $("#grounds").innerHTML = Object.keys(GROUNDS)
      .map((g) => `<button data-ground="${g}" aria-pressed="${g === ground}">${g}</button>`)
      .join("");
    $("#marks").innerHTML = list
      .map(
        (m) =>
          `<div class="markCell"><button class="mark" data-mark="${m.id}" aria-pressed="${m === mark}" aria-label="Show ${m.name} in place" style="--g:${c.bg}"><span class="art" id="art-${m.id}">${markSvg(m, c)}</span><span class="row">${[64, 32, 16].map((s) => markSvg(m, c, s)).join("")}</span></button><div><h3>${m.name}</h3><p>${ABOUT[m.id][0]}</p><p class="dim">${ABOUT[m.id][1]}</p></div></div>`,
      )
      .join("");
    renderPlaces();
  }
  function renderPlaces() {
    const c = GROUNDS[ground];
    const ghost = '<span class="ghost"></span>';
    $("#places").innerHTML = `
<div class="place"><small>Mac Dock</small><div class="dock">${ghost}${ghost}${appIcon(56)}${ghost}${ghost}</div></div>
<div class="place"><small>Phone</small><div class="phone">${ghost.repeat(5)}<span>${appIcon(60)}<span style="display:block;margin-top:5px">Loaf</span></span>${ghost}${ghost}</div></div>
<div class="place"><small>Browser tab</small><div class="browser"><div class="tabs"><span class="tab">${appIcon(16, 0.2)}Loaf</span><span class="tab off"><i></i>Another tab</span></div><div class="url"></div></div></div>
<div class="place"><small>TV launcher</small><div class="tv" style="background:${c.bg}"><svg width="92" height="92" viewBox="0 0 100 100" aria-hidden="true">${mark.draw(c)}</svg><span style="width:132px">${wordSvg("scored", c)}</span></div></div>`;
  }

  const STATES = {
    startup: [
      "Opening",
      "",
      "",
      "Dough rises, three cuts, then the ears: one, a pause, the other. It is a cat by 1.7 seconds. If the app is ready sooner, this is cut short, never waited for.",
    ],
    loafing: [
      "Library",
      "Loafing…",
      "Syncing your library, 214 of 380 titles",
      "Each cut makes an ear flick. Then the stretch: the loaf comes apart, one slice wobbles, the cat looks round to check, looks at you, and pulls itself together.",
    ],
    playback: [
      "Playback",
      "Loafing…",
      "",
      "The lights come up on the screen and it turns its back on you, because the film is starting. One glance over the shoulder to see that you are still there.",
    ],
    empty: [
      "Empty",
      "Nothing saved yet",
      "Titles you add to your library show up here.",
      "It bats the last crumb away and regrets it at once. The crumb comes back by itself.",
    ],
    done: [
      "Done",
      "All synced",
      "380 titles on every device",
      "The only time it jumps. The slices fan out in the air and clap shut on landing.",
    ],
    offline: [
      "Offline",
      "Can’t reach the server",
      "The connection timed out. Trying again in 6 seconds.",
      "The end slice drifts off, the ears go flat, and it shuffles the slice back. Nothing here pretends to be loading.",
    ],
  };
  let state = "loafing";
  let time = 0;
  let playing = !still;
  let rate = 1;
  const box = (name) => (scenes[name].view === "behind" ? "0 0 480 250" : "-10 44 500 204");
  const pct = (t) => Math.min(20, 6 + Math.floor(t * 2.2));
  const LETTERS = { body: "#FFE9C4", cut: "#120B08" };
  const rising = (t) => {
    const w = words.scored(LETTERS);
    const k = (poseAt("startup", t).word || 0) * 0.75;
    return `<svg viewBox="-4 -114 344 120" role="img" aria-label="Loaf" style="overflow:hidden">${w.letters
      .map(
        (l, i) =>
          `<g transform="translate(0 ${at(
            [
              [i * 0.09, 125],
              [i * 0.09 + 0.42, 0, "b"],
            ],
            k,
          )})">${l}</g>`,
      )
      .join("")}</svg>`;
  };

  function openState(name) {
    state = name;
    time = still ? scenes[name].still : 0;
    const [, say, facts, beat] = STATES[name];
    $("#tabs").innerHTML = Object.entries(STATES)
      .map(
        ([id, [label]]) =>
          `<button data-state="${id}" aria-pressed="${id === name}">${label}</button>`,
      )
      .join("");
    $("#screen").innerHTML =
      `${name === "loafing" ? `<div class="shelves">${"<i></i>".repeat(10)}</div>` : ""}<div class="cat"><svg viewBox="${box(name)}" aria-hidden="true"></svg></div>${name === "startup" ? '<div class="wordslot"></div>' : `<p class="say">${say}</p><p class="facts">${facts}</p>`}${name === "playback" ? `<div class="slices">${"<i></i>".repeat(10)}</div>` : ""}${name === "offline" ? '<button class="retry">Try now</button>' : ""}`;
    $("#beat").textContent = beat;
    paintState();
  }
  function paintState() {
    const T = scenes[state].T;
    $("#screen .cat svg").innerHTML = draw(state, time);
    if (state === "startup") $("#screen .wordslot").innerHTML = rising(time);
    if (state === "playback") {
      const mb = pct(time);
      $("#screen .facts").textContent = `Buffering, ${mb} MB of 20 MB`;
      document
        .querySelectorAll(".slices i")
        .forEach((el, i) => el.classList.toggle("on", i < mb / 2));
    }
    const shown = scenes[state].once ? Math.min(time, T) : time % T;
    if (document.activeElement !== $("#scrub") || playing) $("#scrub").value = (shown / T) * 1000;
    $("#clock").textContent = `${shown.toFixed(1)} of ${T.toFixed(1)} s`;
  }
  const setPlaying = (on) => {
    playing = on;
    $("#play").textContent = on ? "Pause" : "Play";
  };

  const heroCat = (t) => {
    const T = scenes.startup.T;
    const [name, u] = t < T ? ["startup", t] : ["loafing", t - T];
    $("#heroCat").innerHTML =
      `<svg viewBox="-10 44 500 204" role="img" aria-label="A cat shaped like a loaf of bread">${draw(name, u)}</svg>`;
    $("#heroWord").innerHTML = rising(Math.min(t, T - 0.1)).replaceAll("#120B08", "#1B120E");
  };
  const TINY = [24, 32, 48];
  const tinyTone = { body: "#F2A050", cut: "#FFE9C4", ink: "#33190F" };
  $("#tiny").innerHTML =
    TINY.map(
      (s) =>
        `<div><svg width="${s}" height="${s}" viewBox="0 0 100 100" aria-hidden="true"></svg><span class="dim">${s} px</span></div>`,
    ).join("") +
    '<p class="dim">In lists and buttons there is no room for a cat, so the mark does the work: three cuts, then the crust heals.</p>';
  const paintTiny = (t) =>
    document
      .querySelectorAll("#tiny svg")
      .forEach((el, i) => (el.innerHTML = small(t, tinyTone, TINY[i])));

  const WORDS = [
    [
      "scored",
      "Night",
      "Scored",
      "Drawn for Loaf. Flat-bottomed letters like loaves in a tin. Each counter is a single cut, and the o has ears.",
    ],
    [
      "risen",
      "Buttercream",
      "Risen",
      "Softer and more storybook. Built on Fraunces, an open-licence typeface, with the o redrawn.",
    ],
    [
      "longL",
      "Toast",
      "Long L",
      "The cat is the first letter. It works as a complete logo without a separate icon.",
    ],
  ];
  $("#words").innerHTML = WORDS.map(
    ([id, g, name, text]) =>
      `<div><div class="wordcard" style="background:${GROUNDS[g].bg}">${wordSvg(id, { ...GROUNDS[g], body: g === "Night" ? "#FFE9C4" : "#33190F", cut: GROUNDS[g].bg, ink: GROUNDS[g].bg })}</div><h3 style="margin-top:16px">${name}</h3><p class="dim">${text}</p></div>`,
  ).join("");
  $("#finalWord").innerHTML = wordSvg("scored", { body: "#33190F", cut: "#FFF1D8" });
  const paintFinal = (t) =>
    ($("#finalCat").innerHTML =
      `<svg viewBox="-10 60 500 188" aria-hidden="true">${draw("empty", t, { shadeA: 0.12 })}</svg>`);

  document.addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    const d = b.dataset;
    if (d.ground) {
      ground = d.ground;
      renderMarks();
      $(`[data-ground="${ground}"]`).focus({ preventScroll: true });
    }
    if (d.mark) {
      mark = list.find((m) => m.id === d.mark);
      wake(d.mark);
      document
        .querySelectorAll(".mark")
        .forEach((el) => el.setAttribute("aria-pressed", el.dataset.mark === d.mark));
      renderPlaces();
    }
    if (d.state) {
      openState(d.state);
      if (!still) setPlaying(true);
      $(`[data-state="${d.state}"]`).focus({ preventScroll: true });
    }
    if (b.id === "play") {
      if (!playing && scenes[state].once && time >= scenes[state].T) time = 0;
      setPlaying(!playing);
    }
    if (b.id === "slow") {
      rate = rate === 1 ? 0.5 : 1;
      b.setAttribute("aria-pressed", rate !== 1);
    }
  });
  document.addEventListener("pointerover", (e) => {
    const m = e.target.closest?.(".mark");
    if (m) wake(m.dataset.mark);
  });
  $("#scrub").oninput = (e) => {
    setPlaying(false);
    time = (e.target.value / 1000) * scenes[state].T * 0.9999;
    paintState();
  };

  // Only what is on screen is drawn.
  const seen = new Set();
  const eye = new IntersectionObserver((entries) =>
    entries.forEach((e) => (e.isIntersecting ? seen.add(e.target.id) : seen.delete(e.target.id))),
  );
  ["heroCat", "screen", "tiny", "finalCat"].forEach((id) => eye.observe($(`#${id}`)));

  renderMarks();
  openState("loafing");
  setPlaying(playing);
  heroCat(still ? 4.4 : 0);
  paintTiny(still ? 1.2 : 0);
  paintFinal(0.9);
  let start;
  let last;
  function frame(now) {
    start ??= now;
    const dt = Math.min(0.05, (now - (last ?? now)) / 1000);
    last = now;
    const t = (now - start) / 1000;
    if (seen.has("heroCat")) heroCat(t);
    if (seen.has("tiny")) paintTiny(t);
    if (seen.has("finalCat")) paintFinal(t);
    if (playing) {
      time += dt * rate;
      // One-off scenes rest a moment before they are shown again.
      if (scenes[state].once && time > scenes[state].T + 1.2) time = 0;
      if (seen.has("screen")) paintState();
    }
    for (const [id, from] of awake) {
      const u = (now - from) / 1000;
      const el = $(`#art-${id} svg`);
      const m = list.find((x) => x.id === id);
      const done = u > 2.4;
      el.innerHTML = `<g transform="${done ? "" : squash(u)}">${m.draw(GROUNDS[ground], false, done ? {} : motionOf(u))}</g>`;
      if (done) awake.delete(id);
    }
    requestAnimationFrame(frame);
  }
  if (!still) requestAnimationFrame(frame);
  else setPlaying(false);
})();
