/**
 * The demo build (`VITE_HARBOR_DEMO=1`): Harbor signed in to an account that doesn't exist,
 * with invented titles and no way to reach a service. It is there so that GitHub's Windows
 * machine can photograph the real pages. vite.config.ts puts this into the page as a script of
 * its own that runs before Harbor's; nothing in the app imports it, so other builds have none.
 */
import { setClock } from "./clock";
import { stayOffline } from "./network";
import { sceneNow, showPages } from "./pages";
import { seed } from "./scenes";
import { useOwnStorage } from "./storage";

const previewOs = window.localStorage.getItem("dev.os");
const storage = useOwnStorage();
if (previewOs) storage.setItem("dev.os", previewOs);
setClock();
stayOffline();
seed(storage, sceneNow());

const inApp = "__TAURI_INTERNALS__" in window;
if (inApp || new URLSearchParams(window.location.search).get("demo") === "pages") {
  window.addEventListener("load", () => void showPages());
}
