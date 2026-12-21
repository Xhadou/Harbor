import { createToggleStore } from "./toggle-store";

const store = createToggleStore();

/** Whether the player layout is being edited over the video; the More menu and the hotkey both open it. */
export const setLayoutEditorOpen = store.set;
export const useLayoutEditorOpen = store.use;
