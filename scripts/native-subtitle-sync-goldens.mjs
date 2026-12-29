// Records what the released app's subtitle sync decides for a set of made-up films, for the Swift port
// in macos/Harbor (Tests/HarborKitTests/Fixtures/subtitles-sync*.json).
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-subtitle-sync-goldens.mjs
//
// The Swift tests only read these files; never edit one to make a test pass. Nothing here touches the
// network or a film: what the native helper and the providers would answer is written below.

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const OUT = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures");
const at = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const load = (p) => at(`lib/subtitles/autosync/${p}`);
// Numbers JSON has no words for.
const write = (name, value) =>
  writeFileSync(
    path.join(OUT, name),
    JSON.stringify(value, (_k, v) => (v === Infinity ? "inf" : v)) + "\n",
  );

let state = 7;
const rnd = () => {
  state = (state + 0x6d2b79f5) >>> 0;
  let t = Math.imul(state ^ (state >>> 15), 1 | state);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const between = (a, b) => a + (b - a) * rnd();
const pick = (list) => list[Math.floor(rnd() * list.length)];
const r3 = (v) => Math.round(v * 1000) / 1000;
const times = (n, f) => Array.from({ length: n }, (_, i) => f(i));

const fit = await load("alignment-fit.ts");
const gate = await load("fp-gate.ts");
const confidence = await load("confidence.ts");
const calibration = await load("calibration.ts");
const matches = await load("dialogue-matches.ts");
const meta = await load("metadata-priors.ts");
const scenes = await load("scene-window.ts");
const dsp = await load("drift-dsp.ts");
const reference = await load("embedded-reference.ts");
const timing = await load("embedded-timing-reference.ts");
const align = await load("monotonic-align.ts");
const pivot = await load("pivot.ts");
const consensus = await load("consensus.ts");
const crowd = await load("crowd-db.ts");
const pipeline = await load("pipeline.ts");
const smart = await load("smart-layer.ts");
const saved = await load("persistence.ts");
const validation = await load("direct-validation.ts");
const html5 = await load("html5-sync.ts");
const playback = await load("playback-timeline-error.ts");
const scene = await load("current-scene.ts");
const lines = await at("lib/subtitles/text-sync.ts");
const arabicQuality = await at("lib/subtitles/arabic-quality.ts");
const delayScope = await at("lib/player/subtitle-delay-scope.ts");
const helpers = await at("views/player/hooks/use-auto-sync.helpers.ts");
// Addresses under strem.io ask the page where it is served from; node has no page.
globalThis.window ??= { location: { hostname: "app.invalid" } };

// --- Made-up dialogue ----------------------------------------------------------------------------

const VOCAB = {
  en: "the and you that with this have what harbour light storm keeper boat letter never again tonight please wait remember morning water door window listen quiet somebody always nothing".split(
    " ",
  ),
  de: "und die der das ist nicht sie ein hafen licht sturm boot brief niemals wieder heute bitte warte erinnern morgen wasser fenster ruhig jemand immer nichts".split(
    " ",
  ),
  ar: "البحر الليل الباب انتظر رسالة صباح ماء نافذة هدوء دائما لا شيء عاصفة قارب ضوء".split(" "),
};
const NAMES = ["Marlow", "Ines", "Captain Reyes", "Dover"];
const line = (l) => {
  const w = times(2 + Math.floor(rnd() * 7), () => pick(VOCAB[l]));
  if (rnd() < 0.12) w.push(pick(NAMES));
  if (rnd() < 0.08) w.push(String(1900 + Math.floor(rnd() * 120)));
  const s = w.join(" ");
  return s[0].toUpperCase() + s.slice(1) + pick([".", ".", ".", "?", "!", "..."]);
};
const film = (n, l, duration) => {
  const cues = [];
  let t = between(5, 20);
  for (let i = 0; i < n && t < duration - 8; i += 1) {
    const len = between(0.9, 4.2);
    cues.push({
      start: r3(t),
      end: r3(t + len),
      text: line(l) + (rnd() < 0.15 ? "\n" + line(l) : ""),
    });
    t += len + between(0.1, (2 * duration) / n - 2.5);
  }
  return cues;
};
const moved = (cues, offset, ratio = 1, noise = 0) =>
  cues.map((c) => ({
    ...c,
    start: r3(c.start * ratio + offset + between(-noise, noise)),
    end: r3(c.end * ratio + offset + between(-noise, noise)),
  }));

// --- Corrections from anchors ---------------------------------------------------------------------

const anchorSets = [[]];
for (let i = 0; i < 60; i += 1) {
  const n = 1 + Math.floor(rnd() * 60);
  const kind = i % 5;
  const off = between(-8, 8);
  const ratio = kind === 2 ? pick([25 / 23.976, 24 / 25, 1.0007, 0.999]) : 1;
  const cut = between(300, 900);
  anchorSets.push(
    times(n, () => {
      const s = between(0, 1500);
      let t = kind === 0 ? s + between(-0.1, 0.1) : s * ratio + off + between(-0.15, 0.15);
      if (kind === 3 && s > cut) t += 3;
      if (rnd() < 0.08) t += between(-40, 40);
      return {
        sourceSec: r3(s),
        targetSec: r3(t),
        ...(rnd() < 0.3 ? { weight: r3(between(0.1, 1)) } : {}),
      };
    }),
  );
}
const fits = anchorSets.map((anchors) => {
  const out = fit.fitPreferredTimeTransform(anchors);
  return { anchors: anchors.map((a) => [a.sourceSec, a.targetSec, a.weight ?? 1]), out };
});

// --- The gate ---------------------------------------------------------------------------------------

const measurement = (kind) => {
  const r = rnd();
  if (r < 0.12)
    return {
      status: "unknown",
      reason: pick([
        "timeout",
        "ffmpeg-unavailable",
        "audio-unavailable",
        "not-supported",
        "insufficient-data",
        "provider-error",
      ]),
    };
  const value = { ncc: r3(between(0, 1)), coverage: r3(between(0.2, 1)), z: r3(between(0, 12)) };
  if (r < 0.25) return { status: "measured", value };
  return {
    status: "measured",
    value,
    validation: {
      kind: "held-out",
      windowIds:
        kind ??
        pick([
          ["a", "b"],
          ["a", "b"],
          ["a", "b"],
          ["a", "c"],
          ["a", "a"],
        ]),
    },
  };
};
const transform = () => {
  const r = rnd();
  if (r < 0.5)
    return {
      kind: "affine",
      offsetSec: r3(pick([between(-5, 5), between(-40, 40), between(-70, 70)])),
      ratio: 1,
    };
  if (r < 0.75)
    return {
      kind: "affine",
      offsetSec: r3(between(-5, 5)),
      ratio: pick([25 / 23.976, 24 / 25, 1.05, 1.2, 0.999]),
    };
  return {
    kind: "piecewise",
    segments: [
      { fromSec: 0, toSec: 500, offsetSec: r3(between(-5, 5)), ratio: 1 },
      { fromSec: 500, toSec: Infinity, offsetSec: r3(between(-35, 35)), ratio: 1 },
    ],
  };
};
const gates = times(600, () => {
  const input = {
    transform: transform(),
    confidence: {
      pCorrect: r3(between(0.3, 1)),
      logOdds: 0,
      conflictK: r3(rnd() < 0.7 ? between(0, 0.3) : between(0, 0.9)),
      agreeingSignals: Math.floor(rnd() * 4),
      perTier: [],
    },
    qualityBefore: measurement(),
    qualityAfter: measurement(),
    bounds: rnd() < 0.3 ? { ...gate.DEFAULT_BOUNDS, maxOffsetSec: 20 } : gate.DEFAULT_BOUNDS,
    exactIdentity: rnd() < 0.3,
    candidateKind: "structural",
    calibrationReady: false,
    structuralAutoApplyEnabled: rnd() < 0.7,
    subtitleFormat: pick(["srt", "srt", "vtt", "ass", "ssa", "unknown"]),
    fitWindowIds: pick([undefined, ["f"], ["f"], ["b"]]),
    asrWordMatch: pick([undefined, undefined, undefined, 0.1, 0.5]),
    priorRuntimeOk: pick([undefined, undefined, true, false]),
    inputAlreadyGood: rnd() < 0.1,
    requireImprovement: rnd() < 0.2,
    offerFloor: pick([undefined, undefined, 0.5]),
  };
  if (input.exactIdentity && rnd() < 0.5) input.candidateKind = "exact-file-hash";
  const plain = ({ bounds, ...rest }) => ({ ...rest, maxOffset: bounds.maxOffsetSec });
  return { in: plain(input), out: gate.evaluateGate(input), best: gate.evaluateBestEffort(input) };
});

// --- Signals -----------------------------------------------------------------------------------------

const TIERS = [
  "hash_exact",
  "crowd_db",
  "vad_affine",
  "vad_piecewise",
  "asr_match",
  "consensus",
  "metadata_prior",
];
const GROUP = {
  hash_exact: "hash",
  crowd_db: "crowd",
  vad_affine: "vad",
  vad_piecewise: "vad",
  asr_match: "asr",
  consensus: "consensus",
  metadata_prior: "meta",
};
const fusions = times(150, () => {
  const signals = times(1 + Math.floor(rnd() * 5), () => {
    const tier = pick(TIERS);
    return {
      tier,
      rawScore: r3(rnd()),
      calibrator: calibration.calibratorFor(calibration.DEFAULT_BUNDLE, tier),
      reliability:
        rnd() < 0.5 ? calibration.reliabilityFor(calibration.DEFAULT_BUNDLE, tier) : r3(rnd()),
      independenceGroup: tier === "consensus" && rnd() < 0.5 ? "content" : GROUP[tier],
      clearedFloor: rnd() < 0.7,
      ...(rnd() < 0.3 ? { supportsWrong: r3(rnd()) } : {}),
      ...(tier === "crowd_db" ? { crowdTier: pick(["A", "B", "C"]) } : {}),
    };
  });
  const { pCorrect, conflictK, agreeingSignals } = confidence.fuseConfidence(signals);
  return {
    signals: signals.map(({ calibrator, ...s }) => s),
    out: { pCorrect, conflictK, agreeingSignals },
  };
});

// --- Words -------------------------------------------------------------------------------------------

const RAW = [
  "Hello there.",
  "<i>Hello</i> there!",
  "- What?\n- Nothing.",
  "MARLOW: Get in the boat.",
  "[door slams]",
  "(sighs) Not again.",
  "♪ ♪",
  "♪ La la ♪",
  "Subtitles by someone",
  "www.example.com",
  "Synced and corrected by nobody",
  "Directed by Somebody",
  "{\\an8}Up here",
  "Dr. Reyes: 24.5 percent",
  "  ",
  "Oh",
  "Hm?",
  "I'll be back & ready &amp; waiting",
  "مَرْحَبًا يا أَصدقاء",
  "إلى أين؟ ٢٠٢٤",
  "[موسيقى]",
  "Привет, мир!",
  "これは何ですか？",
  "Line one\nLine two\r\nLine three",
  "—Really?",
  "THE END",
  "Production Designer: X",
  "Editor",
  "http://a.b/c see this",
  "Music by the sea",
  "Übergröße, bitte!",
  "ÇA VA?",
];
const words = RAW.map((t) => ({
  raw: t,
  spoken: matches.isLikelyDialogueCue(t),
  en: consensus.normalizeLine(t, "en"),
  ar: consensus.normalizeLine(t, "ar"),
  line: matches.normalizedDialogueCue(t, "en"),
}));

const filmsUsed = [];
const keep = (cues) => filmsUsed.push(cues.map((c) => [c.start, c.end, c.text])) - 1;

const lineMatches = times(12, (i) => {
  const base = film(80, pick(["en", "de", "ar"]), 1200);
  const own = moved(base, between(-6, 6), 1, 0.05);
  const windows = [100, 560, 1000].map((s) => ({
    startSec: s,
    cues: base.filter((c) => c.start >= s && c.start < s + 90 && rnd() < 0.9),
  }));
  // Some releases break the same sentence differently.
  if (i % 3 === 0)
    for (const w of windows)
      for (let k = 0; k + 1 < w.cues.length; k += 3) {
        const [a, b] = [w.cues[k], w.cues[k + 1]];
        w.cues.splice(k, 2, { start: a.start, end: b.end, text: `${a.text} ${b.text}` });
      }
  return {
    own: keep(own),
    windows: windows.map((w) => keep(w.cues)),
    out: matches.matchDialogueAnchors(own, windows, "en"),
  };
});

// --- Whether it can be this film's -----------------------------------------------------------------

const contents = times(60, () => {
  const l = pick(["en", "de"]);
  const duration = pick([1200, 2400, 5400]);
  const own = film(pick([5, 40, 120]), l, duration * pick([1, 1, 0.5, 0.33, 1.3, 1.6]));
  const shift = pick([0, 0, 40, 700]);
  const cues = moved(own, shift);
  const langs = pick([["en"], ["de", "en"], [], ["fr"]]);
  const v = meta.classifyContent({
    videoDurationSec: duration,
    sub: meta.subtitleShapeFromCues(
      cues.map((c) => [c.start, c.end]),
      cues.map((c) => c.text),
    ),
    facts: [],
    wantLangs: langs,
  });
  return {
    cues: keep(cues),
    duration,
    langs,
    against: v.supportsWrong ?? meta.metadataEvidence(v).supportsWrong ?? 0,
    hard: v.hardRefuse === true,
    reasons: v.reasons,
  };
});

// --- Scenes, speech ----------------------------------------------------------------------------------

const sceneCases = times(40, (i) => {
  const duration = pick([40, 600, 1500]);
  const cues = film(pick([10, 60, 200]), "en", duration);
  const position = r3(between(-20, duration + 20));
  const buffered =
    i % 3 === 0
      ? times(1 + Math.floor(rnd() * 3), () => {
          const s = between(0, duration);
          return { start: r3(s), end: r3(s + between(5, 160)) };
        })
      : undefined;
  const length = pick([45, 45, 20]);
  const out = scenes.rankDialogueScenes(cues, position, duration, length, buffered);
  const retry = out[0]
    ? scenes.selectPlaybackRetryScene(out, position, out[0].startSec)
    : undefined;
  return {
    cues: keep(cues),
    duration,
    position,
    buffered,
    length,
    out: out.slice(0, 6),
    count: out.length,
    retry: retry?.startSec ?? null,
  };
});

const speechOf = (cues) =>
  cues
    .filter(() => rnd() < 0.92)
    .map((c) => [r3(c.start + between(0, 0.2)), r3(c.end - between(0, 0.3))]);
const speeches = times(24, (i) => {
  const duration = 1800;
  const base = film(pick([150, 260]), "en", duration);
  const offset = pick([0, 0.1, 2.7, -4, 12, 35]);
  const ratio = i % 4 === 3 ? pick([1.001, 0.998, 1.004]) : 1;
  const own = moved(base, -offset, 1 / ratio).map((c) => [c.start, c.end]);
  const windows = smart
    .denseAsrWindows(duration)
    .map((w) => ({ startSec: r3(w.startSec), lenSec: pick([12, 30, 45]) }));
  const speech = i % 7 === 6 ? speechOf(film(200, "en", duration)) : speechOf(base);
  return {
    speech,
    own,
    windows,
    duration,
    scene: dsp.crossLanguagePlaybackOffset(speech, own, windows, 30),
    film: dsp.crossLanguageSpeechTransform(speech, own, windows, 30, duration),
  };
});

// --- A subtitle inside the film ---------------------------------------------------------------------

const tracks = times(40, () => {
  const all = times(1 + Math.floor(rnd() * 5), (k) => ({
    id: String(k),
    kind: "subtitle",
    external: false,
    lang: pick(["en", "eng", "de", "fr", undefined, "und"]),
    codec: pick(["subrip", "ass", "hdmv_pgs_subtitle", "webvtt", "dvd_subtitle", "mov_text"]),
    label: pick(["", "Forced", "Signs & Songs", "Commentary", "Full"]),
    forced: rnd() < 0.15,
  }));
  const own = { id: "x", kind: "subtitle", external: true, lang: pick(["en", "de", "", "ar"]) };
  const any = rnd() < 0.4;
  return {
    tracks: all,
    lang: own.lang,
    any,
    out: reference.chooseEmbeddedReferenceTrack([...all, own], own, any)?.index ?? null,
  };
});
const references = times(20, (i) => {
  const duration = pick([1300, 2600]);
  const base = film(duration / 6, "en", duration);
  const offset = pick([0, 0.1, 1.8, -3.2, 20, 70]);
  const ratio = i % 5 === 4 ? pick([25 / 24, 1.0005]) : 1;
  const own = moved(base, offset, ratio, pick([0.02, 0.1, 0.4])).map((c) =>
    rnd() < 0.05 ? { ...c, text: line("en") } : c,
  );
  const focus = r3(between(0, duration));
  const windows = reference.embeddedReferenceWindows(duration, focus);
  const regions = windows.map((w) => ({
    ...w,
    cues: base.filter((c) => c.start >= w.startSec && c.start < w.startSec + w.lenSec),
  }));
  if (i % 9 === 8) regions[2] = { ...regions[2], cues: regions[1].cues };
  const picked = (f) =>
    f && {
      transform: f.transform,
      matchCount: f.matchCount,
      heldOutCount: f.heldOutCount,
      regionCount: f.regionCount,
      medianErrorSec: f.medianErrorSec,
      p90ErrorSec: f.p90ErrorSec,
      alreadyAligned: f.alreadyAligned,
      strongOffset: f.strongOffset,
      localOnly: f.localOnly === true,
      maximumChangeSec: f.maximumChangeSec,
    };
  return {
    own: keep(own),
    duration,
    focus,
    windows,
    regions: regions.map((w) => keep(w.cues)),
    whole: picked(reference.fitEmbeddedReference(own, regions, "en", duration)),
    scene: picked(reference.fitFocusedEmbeddedReference(own, regions, "en", focus)),
    timing: picked(timing.fitEmbeddedTimingReference(own, regions, duration)),
  };
});

// --- Two languages -----------------------------------------------------------------------------------

const aligned = times(24, (i) => {
  const base = film(pick([6, 30, 90]), "en", 1200);
  const own = moved(base, between(-3, 3))
    .filter(() => rnd() < 0.95)
    .map((c) => ({ ...c, text: line(i % 2 ? "de" : "ar") + (/\d{4}/.exec(c.text)?.[0] ?? "") }));
  const other = [...base];
  for (let k = 3; k + 1 < other.length; k += 7)
    other.splice(k, 2, {
      start: other[k].start,
      end: other[k + 1].end,
      text: other[k].text + " " + other[k + 1].text,
    });
  const out = align.alignCuesMonotonically(own, i === 5 ? [] : other);
  return { own: keep(own), other: keep(i === 5 ? [] : other), out };
});
const pivotGates = times(120, () => {
  const e = {
    pivotAudioValidated: rnd() < 0.9,
    pivotAudioScore: r3(between(0.4, 1)),
    pivotAudioCoverage: r3(between(0.4, 1)),
    pivotWrongCut: rnd() < 0.05,
    pivotHealthy: rnd() < 0.95,
    targetHealthy: true,
    formatSafe: true,
    anchorCount: Math.floor(between(3, 40)),
    targetCoverage: r3(between(0.3, 1)),
    regionCoverage: {
      beginning: r3(between(0.2, 1)),
      middle: r3(between(0.2, 1)),
      end: r3(between(0.2, 1)),
    },
    heldOutCount: 4,
    heldOutMedianResidualSec: pick([undefined, r3(between(0, 2))]),
    qualityBefore: pick([undefined, r3(rnd())]),
    qualityAfter: r3(rnd()),
    finalCoverage: 0.8,
    heldOutAudioMeasured: true,
    finalWrongCut: rnd() < 0.05,
    releaseAgreement: true,
    independentEvidenceGroups: 3,
    calibrationReady: false,
    bestEffort: false,
  };
  return { in: e, out: pivot.evaluatePivotGate(e) };
});
const pivotRanks = times(20, () => {
  const all = times(8, (k) => ({
    id: `${pick(["a", "b"])}${k}`,
    language: pick(["en", "eng", "de", "en-US"]),
    exactRelease: rnd() < 0.2,
    releaseScore: pick([0.42, 0.72, 0.92, 1.4]),
    wrongEditionRisk: pick([0, 0.2, 0.2]),
    popularity: pick([0, 10, 10, 500]),
  }));
  return { in: all, out: pivot.rankPivotCandidates(all, "en").map((c) => c.id) };
});
const health = ["سطر جيد هنا", "ha\u0081lt", "bad \uFFFD", "", "\u202Bسطر", "Hello"].map((t) => {
  const cues = times(12, (k) => ({
    start: k * 4,
    end: k * 4 + 2,
    text: t || (k < 1 ? "" : "سطر"),
  }));
  const raw = cues.map((c) => c.text).join("\n");
  const q = arabicQuality.analyzeArabicSubtitleQuality(raw, cues);
  return { text: t, ar: q.healthy && q.arabicCueRatio >= 0.5 };
});

// --- Other people's files -----------------------------------------------------------------------------

const srt = (cues) =>
  cues
    .map((c, i) => {
      const f = (v) => {
        const ms = Math.round(v * 1000);
        const p = (n, k = 2) => String(n).padStart(k, "0");
        return `${p(Math.floor(ms / 3600000))}:${p(Math.floor(ms / 60000) % 60)}:${p(Math.floor(ms / 1000) % 60)},${p(ms % 1000, 3)}`;
      };
      return `${i + 1}\n${f(c.start)} --> ${f(c.end)}\n${c.text}\n`;
    })
    .join("\n");
const addon = {
  transportUrl: "https://films.example/manifest.json",
  manifest: {
    id: "x",
    name: "Films",
    version: "1",
    resources: ["subtitles"],
    types: ["movie"],
    catalogs: [],
    idPrefixes: ["tt"],
  },
};
const consensusCases = [];
for (const kind of ["right", "right", "wrong", "onlyOne", "onlyOneWrong", "few", "drift", "none"]) {
  const base = film(90, "en", 1500);
  const other = film(90, "en", 1500);
  const own =
    kind === "wrong" || kind === "onlyOneWrong"
      ? other
      : moved(base, 2.5, kind === "drift" ? 1.001 : 1);
  const files = {
    os: [moved(base, 0, 1, 0.05), moved(base, 0.02, 1, 0.05)],
    addon: [moved(base, 0.01, 1, 0.05), moved(other, 9)],
  };
  if (kind.startsWith("onlyOne")) files.addon = [];
  if (kind === "few") {
    files.os = [base.slice(0, 12)];
    files.addon = [base.slice(0, 5)];
  }
  if (kind === "none") {
    files.os = [];
    files.addon = [];
  }
  const body = {},
    asked = [];
  const row = (s) => (cues, i) => {
    const url = `https://files.example/${s}-${i}.srt`;
    body[url] = [cues, s === "os" ? "opensubtitles" : "addon"];
    return { id: `${s}${i}`, url, lang: "eng" };
  };
  const rows = { os: files.os.map(row("os")), addon: files.addon.map(row("addon")) };
  const real = globalThis.fetch;
  globalThis.fetch = async (input) => {
    const url = String(input?.url ?? input);
    if (body[url]) {
      asked.push(url);
      return new Response(srt(body[url][0]), {
        status: 200,
        headers: { "content-type": "text/plain" },
      });
    }
    const list = url.includes("films.example")
      ? rows.addon
      : url.includes("strem.io")
        ? rows.os
        : [];
    return new Response(JSON.stringify({ subtitles: list }), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  };
  const out = await consensus.runConsensus(
    {
      mediaUrl: "",
      sourceKind: "http",
      durationSec: 1500,
      cues: own.map((c) => [c.start, c.end]),
      cueText: own.map((c) => c.text),
      subtitleLanguage: "en",
      languages: ["en"],
      meta: { imdbId: "tt1234567" },
    },
    {
      providers: { wyzie: false, addons: true, opensubtitles: true },
      gatherAddons: async () => [addon],
      preferredLangs: ["en"],
    },
  );
  globalThis.fetch = real;
  consensusCases.push({
    kind,
    own: keep(own),
    peers: asked.map((url) => ({ url, source: body[url][1], cues: keep(body[url][0]) })),
    out,
  });
}

// --- The whole decision, with everything outside scripted -------------------------------------------

const heldOut = (value, ids) => ({
  status: "measured",
  value,
  validation: { kind: "held-out", windowIds: ids },
});
const runs = [];
const runFilms = times(6, (i) => keep(film(pick([90, 140]), i === 5 ? "de" : "en", 1500)));
const cuesOf = (i) => filmsUsed[i].map(([start, end, text]) => ({ start, end, text }));
for (let i = 0; i < 700; i += 1) {
  const own = pick(runFilms);
  const cues = cuesOf(own);
  const q = (lo, hi) => ({
    ncc: r3(between(lo, hi)),
    coverage: r3(between(0.45, 1)),
    z: r3(between(2, 12)),
  });
  const s = {
    own,
    kind: pick(["local", "local", "http", "hls", "debrid", "torrent"]),
    duration: pick([1500, 1500, 1500, 1000]),
    runtime: pick([undefined, 1500, 1495, 1700, 5400]),
    audioLang: pick(["en", "en", null, "de"]),
    subLang: pick(["en", "en", "en", null]),
    format: pick(["srt", "srt", "vtt", "ass", "unknown"]),
    hard: rnd() < 0.5,
    mayApply: rnd() < 0.7,
    before:
      rnd() < 0.25
        ? pick(["timeout", "audio-unavailable", "insufficient-data"])
        : rnd() < 0.12
          ? q(0.8, 1)
          : q(0, 0.6),
    after: rnd() < 0.08 ? "timeout" : q(0.3, 1),
    hash:
      rnd() < 0.15
        ? {
            raw: r3(between(0.2, 1)),
            swap: rnd() < 0.7,
            swapCues: rnd() < 0.7,
            swapAfter: q(0.3, 1),
          }
        : null,
    crowd:
      rnd() < 0.2
        ? {
            offset: r3(between(-6, 6)),
            raw: r3(rnd()),
            votes: Math.floor(rnd() * 8),
            tier: pick(["A", "B", "C"]),
          }
        : null,
    others:
      rnd() < 0.65
        ? {
            verdict: pick(["right", "right", "wrong", "unknown"]),
            best: rnd() < 0.6,
            agreement: r3(between(0.4, 1)),
            shift: rnd() < 0.8 ? r3(between(-6, 6)) : null,
            noise: pick([0.1, 0.1, 5]),
          }
        : null,
    speech:
      rnd() < 0.7
        ? {
            offset: r3(between(-8, 8)),
            ratio: pick([1, 1, 25 / 24]),
            raw: r3(between(0.3, 1)),
            coverage: r3(between(0.5, 1)),
            windows: rnd() < 0.7 ? ["f1", "f2"] : [],
          }
        : null,
    pieces: rnd() < 0.3 ? { offset: r3(between(-4, 4)), raw: r3(between(0.4, 1)) } : null,
    heard: rnd() < 0.4 ? { shift: r3(between(-5, 5)), lang: pick(["en", null]) } : null,
    weak: rnd() < 0.5,
  };
  let anchors = null;
  if (s.others?.shift != null)
    anchors = cues
      .filter((_, k) => k % 4 === 0)
      .map((c) => [
        c.start,
        r3(c.start + s.others.shift + between(-s.others.noise, s.others.noise)),
      ]);
  if (s.others) s.others.anchors = anchors;
  const measured = (v) =>
    typeof v === "string"
      ? { status: "unknown", reason: v }
      : heldOut(v, ["validation-middle-a", "validation-middle-b"]);
  const isIdentity = (t) => t.kind === "affine" && t.offsetSec === 0 && t.ratio === 1;
  const swapCues = [
    [1, 2],
    [3, 4],
    [5, 6],
    [7, 8],
    [9, 10],
  ];
  if (s.heard)
    s.heard.phrases = smart
      .denseAsrWindows(s.duration)
      .flatMap((w) => cues.filter((c) => c.start >= w.startSec && c.start < w.startSec + w.lenSec))
      .map((c) => ({
        start: r3(c.start + s.heard.shift),
        end: r3(c.end + s.heard.shift),
        text: c.text,
      }));
  const ports = {
    measureQuality: async (ctx, t) =>
      measured(
        ctx.cues.length === swapCues.length ? s.hash.swapAfter : isIdentity(t) ? s.before : s.after,
      ),
    diagnosticNotes: () => (s.weak ? ["vad:low-confidence-ncc-0.31"] : []),
  };
  if (s.hash) {
    ports.hashExact = async () => ({
      transform: { kind: "affine", offsetSec: 0, ratio: 1 },
      rawScore: s.hash.raw,
      subSwap: s.hash.swap ? { url: "os:file:5", format: "srt" } : undefined,
    });
    ports.resolveSwapCues = async () =>
      s.hash.swapCues ? { cues: swapCues, cueText: swapCues.map(() => "x") } : null;
  }
  if (s.crowd)
    ports.crowdDb = async () => ({
      transform: { kind: "affine", offsetSec: s.crowd.offset, ratio: 1 },
      rawScore: s.crowd.raw,
      votes: s.crowd.votes,
      verified: true,
      tier: s.crowd.tier,
    });
  if (s.others)
    ports.consensus = async () => ({
      verdict: s.others.verdict,
      bestCandidate: s.others.best
        ? { url: "https://x/y.srt", lang: "en", source: "addon", format: "srt" }
        : null,
      agreement: s.others.agreement,
      textAnchors: anchors,
    });
  if (s.speech)
    ports.vadAffine = async () => ({
      transform: { kind: "affine", offsetSec: s.speech.offset, ratio: s.speech.ratio },
      rawScore: s.speech.raw,
      quality: { ncc: s.speech.raw, coverage: s.speech.coverage, z: 8 },
      fitWindowIds: s.speech.windows.length ? s.speech.windows : undefined,
    });
  if (s.pieces)
    ports.vadPiecewise = async () => ({
      transform: {
        kind: "piecewise",
        segments: [
          { fromSec: 0, toSec: 700, offsetSec: 0, ratio: 1 },
          { fromSec: 700, toSec: Infinity, offsetSec: s.pieces.offset, ratio: 1 },
        ],
      },
      rawScore: s.pieces.raw,
      quality: { ncc: s.pieces.raw, coverage: 0.8, z: 8 },
      fitWindowIds: s.speech?.windows.length ? s.speech.windows : undefined,
    });
  if (s.heard)
    ports.asrTranscribe = async () => ({
      phrases: s.heard.phrases,
      detectedLanguage: s.heard.lang,
    });
  const ctx = {
    mediaUrl: "x",
    sourceKind: s.kind,
    durationSec: s.duration,
    cues: cues.map((c) => [c.start, c.end]),
    cueText: cues.map((c) => c.text),
    audioLanguage: s.audioLang,
    subtitleLanguage: s.subLang,
    preferredSubtitleLanguages: ["en"],
    subtitleFormat: s.format,
    languages: ["en"],
    meta: s.runtime ? { expectedRuntimeSec: s.runtime } : undefined,
  };
  const o = await pipeline.runAutoSync(ctx, ports, {
    tryHarder: s.hard,
    allowStructuralAutoApply: s.mayApply,
  });
  runs.push({
    in: s,
    out: {
      decision: o.decision.decision,
      reason: o.decision.reason,
      rule: o.decision.bindingRule,
      chance: o.decision.pCorrect,
      candidate: o.candidate,
      swap: o.subSwap?.url ?? null,
      best: o.bestEffort === true,
      tiers: o.tiersRun,
      refusal: null,
      pivot: helpers.shouldAttemptAudioPivot(o),
      listen: helpers.shouldFallbackToPlayback(o, s.kind, true),
      score: helpers.outcomeScore(o),
    },
  });
}

// --- By lines, delays, files -------------------------------------------------------------------------

const byLines = times(40, () => {
  const cues = film(20, "en", 200);
  const n = Math.floor(rnd() * 4);
  const points = times(n, () => {
    const c = pick(cues);
    return { t: c.start, at: r3(c.start + pick([2, 2.1, between(-9, 9)])) };
  });
  const nudge = pick([0, 0.1, -0.3]);
  const parts =
    rnd() < 0.4
      ? [
          { startIdx: 2, endIdx: 6, offsetSec: 1.5 },
          { startIdx: 5, endIdx: 9, offsetSec: -0.2 },
        ]
      : [];
  return {
    cues: keep(cues),
    points: points.map((p) => [p.t, p.at]),
    nudge,
    parts,
    out: lines.applyLinear(cues, points, nudge, parts).map((c) => [c.start, c.end]),
  };
});
const rewritten = times(12, () => {
  const cues = film(25, "en", 700);
  const t = transform();
  return {
    cues: keep(cues),
    transform: t,
    out: html5.transformCues(cues, t).map((c) => [c.start, c.end, c.text]),
  };
});
const delays = [undefined, true, false].flatMap((external) =>
  [undefined, 0.4, 130, -3].flatMap((v) =>
    [undefined, "external", "embedded"].map((k) => ({
      external: external ?? null,
      saved: v ?? null,
      kind: k ?? null,
      out: delayScope.initialDelayForSelectedTrack(
        external === undefined ? null : { external },
        v,
        k,
      ),
    })),
  ),
);

const provenance = [
  "direct-middle-held-out-v2",
  "direct-explicit-held-out-v1",
  "torrent-middle-held-out-v1",
  "torrent-explicit-held-out-v1",
  undefined,
];
const scores = times(160, () => {
  const windows = pick([
    [],
    [],
    [
      { id: "p1", fromSec: 10, toSec: 26 },
      { id: "p2", fromSec: 40, toSec: 56 },
    ],
  ]);
  const native = {
    ncc: r3(between(-0.2, 1)),
    coverage: r3(rnd()),
    z: r3(between(0, 9)),
    windowIds: windows.length
      ? pick([["p1", "p2"], ["p2", "p1"], ["p1"]])
      : pick([
          ["validation-middle-a", "validation-middle-b"],
          ["validation-middle-a"],
          ["validation-middle-a", "validation-middle-a"],
        ]),
    windows: windows.map((w) => ({ ...w, toSec: w.toSec + pick([0, 0, 0.001, 0.01]) })),
    provenance: pick(provenance),
    requestProvenance: pick([undefined, "p", "p"]),
  };
  const request = pick([
    undefined,
    {
      purpose: "validation",
      excludeWindowIds: pick([undefined, ["f"], ["validation-middle-a"], ["p1"]]),
      validationWindows: windows,
      validationProvenance: pick([undefined, "p"]),
    },
  ]);
  const source = pick(["direct", "torrent"]);
  if (rnd() < 0.6)
    native.provenance = `${source}-${windows.length ? "explicit-held-out-v1" : source === "direct" ? "middle-held-out-v2" : "middle-held-out-v1"}`;
  const m = validation.nativeScoreMeasurement(native, request, "m", source);
  return {
    native,
    request: request ?? null,
    source,
    out: {
      ncc: m.value?.ncc ?? null,
      reason: m.reason ?? null,
      ids: m.validation?.windowIds ?? null,
    },
  };
});

// --- What is kept, and the viewer's own server --------------------------------------------------------

const keptCues = film(30, "ar", 300);
const mediaKey = JSON.stringify(["tt1", 1, 2, ["torrent", "abc", 0]]);
const audioKey = JSON.stringify([0, "eng", "eac3", null]);
const store = {};
globalThis.localStorage = {
  getItem: (k) => store[k] ?? null,
  setItem: (k, v) => {
    store[k] = v;
  },
  removeItem: (k) => {
    delete store[k];
  },
};
const nowReal = Date.now;
Date.now = () => 1700000000000;
const kept = {
  cues: keep(keptCues),
  mediaKey,
  audioKey,
  fingerprint: saved.subtitleCueFingerprint(keptCues),
  ids: [
    saved.saveAutoSyncCorrection({
      mediaKey,
      audioKey,
      cues: keptCues,
      transform: { kind: "affine", offsetSec: -2.71, ratio: 1 },
      scope: "episode",
      verified: true,
      embeddedReference: false,
    }),
    saved.saveAutoSyncCorrection({
      mediaKey: JSON.stringify(["tt2", null, null, ["url", "file:///a/ü.mkv"]]),
      audioKey,
      cues: keptCues,
      transform: {
        kind: "piecewise",
        segments: [
          { fromSec: 0, toSec: 100, offsetSec: 1, ratio: 1 },
          { fromSec: 100, toSec: Infinity, offsetSec: 2, ratio: 1 },
        ],
      },
      scope: "scene",
      focusSec: 120.5,
      verified: false,
      embeddedReference: true,
    }),
  ],
};
kept.document = store["harbor.subtitle.autosync.v1"];
Date.now = nowReal;

const crowdCases = [];
for (const answer of [
  { offsetMs: -2700, ratio: 1, confidence: 0.9, tier: "A", votes: 4 },
  {
    offsetMs: 100,
    confidence: 1.4,
    tier: "B",
    votes: 2.6,
    anchors: [
      [500000, 900],
      [1000, 200],
      [250000, 400],
    ],
  },
  { offsetMs: "300", ratio: null, confidence: 0.5, tier: "C" },
  { offsetMs: 1, confidence: 0, tier: "A" },
  { offsetMs: 1, confidence: 0.5, tier: "Z" },
  { confidence: 0.5, tier: "A" },
]) {
  const real = globalThis.fetch,
    asked = [];
  globalThis.fetch = async (input) => {
    asked.push(String(input?.url ?? input));
    return new Response(JSON.stringify(answer), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  };
  const cues = film(20 + crowdCases.length, "en", 300);
  const ctx = {
    mediaUrl: "",
    sourceKind: "http",
    durationSec: 300.25,
    cues: cues.map((c) => [c.start, c.end]),
    languages: [],
    moviehash: "0123456789abcdef",
    meta: { imdbId: "tt1234567" },
  };
  const out = await crowd.lookupCrowdSync(ctx, {
    baseUrl: "https://sync.example//",
    userAgent: "Harbor autosync",
  });
  const lookup = asked[0];
  let body = null;
  globalThis.fetch = async (_input, init) => {
    body = JSON.parse(init.body);
    return new Response(JSON.stringify({ accepted: true }), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  };
  await crowd.reportVerifiedSync(ctx, { kind: "affine", offsetSec: -2.7104, ratio: 1 }, 0.91, {
    baseUrl: "https://sync.example",
  });
  globalThis.fetch = real;
  crowdCases.push({ cues: keep(cues), answer, lookup, out, body });
}

const codes = [
  "cache-audio-timeline-unverified: x",
  "cache-subtitle-insufficient",
  "cache-audio-timeline-new-thing",
  "ffmpeg-timeout",
  "cache-subtitle-timeout",
].map((c) => [c, playback.playbackTimelineFailure(c)?.message ?? null]);
const readable = [
  "https://a.b/c.mkv",
  "http://127.0.0.1:1234/x",
  "http://localhost/x",
  "file:///a",
  "/a/b.mkv",
  "https://[::1]/x",
  "http://192.168.1.4/x",
  "http://0.0.0.0/x",
].map((u) => [u, scene.supportsCurrentSceneRead(u)]);

write("subtitles-sync.json", {
  films: filmsUsed,
  fits,
  gates,
  fusions,
  words,
  lineMatches,
  contents,
  scenes: sceneCases,
  speeches,
  tracks,
  references,
  aligned,
  pivotGates,
  pivotRanks,
  health,
  consensus: consensusCases,
  byLines,
  rewritten,
  delays,
  scores,
  kept,
  crowd: crowdCases,
  codes,
  readable,
  windows: [0, 8, 60, 600, 1500, 9000].map((d) => [d, smart.denseAsrWindows(d)]),
});
write("subtitles-sync-runs.json", {
  films: runFilms.map((i) => filmsUsed[i]),
  index: runFilms,
  runs,
});
console.log(
  Object.fromEntries(
    runs.reduce(
      (m, r) =>
        m.set(
          `${r.out.decision} ${r.out.rule}`,
          (m.get(`${r.out.decision} ${r.out.rule}`) ?? 0) + 1,
        ),
      new Map(),
    ),
  ),
);
console.log(
  "consensus",
  consensusCases.map((c) =>
    [c.kind, c.out?.verdict, c.out?.textAnchors?.length, c.peers.length].join(" "),
  ),
);
