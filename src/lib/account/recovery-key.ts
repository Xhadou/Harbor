/** A recovery key as it is written: four blocks of five, whatever they were typed or pasted with. */
export const RECOVERY_KEY_BLOCKS = 4;
export const RECOVERY_KEY_BLOCK = 5;
export const RECOVERY_KEY_LENGTH = RECOVERY_KEY_BLOCKS * RECOVERY_KEY_BLOCK;

export const cleanRecoveryKey = (text: string) => text.toUpperCase().replace(/[^0-9A-Z]/g, "");

export const isWholeRecoveryKey = (text: string) =>
  cleanRecoveryKey(text).length >= RECOVERY_KEY_LENGTH;

export function groupRecoveryKey(text: string): string {
  const key = cleanRecoveryKey(text).slice(0, RECOVERY_KEY_LENGTH);
  return key.match(new RegExp(`.{1,${RECOVERY_KEY_BLOCK}}`, "g"))?.join("-") ?? "";
}

/** Put into its blocks while it grows; taking a letter off leaves the rest alone. */
export function typedRecoveryKey(before: string, now: string): string {
  const grew =
    now.length > before.length + 1 || (now.length > before.length && now.startsWith(before));
  return grew ? groupRecoveryKey(now) : now;
}
