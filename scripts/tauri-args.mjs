// Shared argument policy for the Harbor Tauri launcher.

// The Mac and Windows editions leave the optional parts out of the native side as well as
// the frontend (vite.config.ts reads the same HARBOR_EDITION). Plugins stay, and Silero
// speech detection is built in (the Auto Sync playback path needs it); one resource folder
// is struck from the bundle: the Android extension runtime.
const EDITIONS = { darwin: "mac", win32: "windows" };

export function desktopEdition(platform) {
  return EDITIONS[platform] ?? "full";
}

export function shouldBuildDesktopEdition(platform, args, env) {
  const command = args[0];
  return (
    platform in EDITIONS &&
    env.HARBOR_EDITION !== "full" &&
    (command === "dev" || command === "build") &&
    !args.includes("-h") &&
    !args.includes("--help") &&
    !args.includes("--version")
  );
}

// A null in a merged config removes the key (JSON Merge Patch).
const WITHOUT_UNUSED_RESOURCES = JSON.stringify({
  bundle: { resources: { "resources/capstan/": null } },
});

// Cargo's own flags go after the `--` that ends the Tauri options.
export function addDesktopEditionArgs(args) {
  const cargo = ["--no-default-features", "--features", "plugins,silero-vad"];
  const [command, ...rest] = args;
  const tauri = [command, "--config", WITHOUT_UNUSED_RESOURCES, ...rest];
  const divider = tauri.indexOf("--");
  if (divider < 0) return [...tauri, "--", ...cargo];
  return [...tauri.slice(0, divider + 1), ...cargo, ...tauri.slice(divider + 1)];
}
