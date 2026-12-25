import { invoke } from "@tauri-apps/api/core";
import { Update } from "@tauri-apps/plugin-updater";

type FoundUpdate = ConstructorParameters<typeof Update>[0];

/**
 * The plugin's `check`, through a client that gives up on a server address that never answers.
 * With `edition` it finds that Mac edition, at this version or a newer one.
 */
export async function check(options: {
  timeout: number;
  edition?: "swift";
}): Promise<Update | null> {
  const found = await invoke<FoundUpdate | null>("app_update_check", options);
  return found ? new Update(found) : null;
}
