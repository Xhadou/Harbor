import { takeOwnSecret } from "@/lib/profile-sync/account-signins";

// Earlier builds signed in to Stremboxd and kept the token. That sign-in is removed; the
// username it held stays, for the friends' reviews.

const KEY = "harbor.letterboxd.session.v1";

export function retireLetterboxdSignIn(keepUsername: (username: string) => void): void {
  const raw = takeOwnSecret(KEY);
  if (!raw) return;
  try {
    const { username } = JSON.parse(raw) as { username?: unknown };
    if (typeof username === "string" && username) keepUsername(username);
  } catch {
    /* unreadable: only deleted */
  }
}
