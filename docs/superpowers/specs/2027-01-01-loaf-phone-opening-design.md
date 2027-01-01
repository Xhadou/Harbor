# The phones' opening

**Why:** the iPhone app starts on a blank screen and the Android one on the cat's icon; neither shows the name. Asked for with Claude's start screen as the example: the lettering, "with a great animation".

**What it is:** a white bun on black runs out to a loaf, its four slices become L, o, a, f, the o gets its ears, and the two cuts open like eyes. The word stands at 2 s. Then it goes, and the first page comes up: 2.6 s in all, and a quarter of a second more on the iPhone, where iOS first fades its own start screen away. The film and its maths are in `docs/identity/v2/phone-launch`.

The first draft went on through the o's eye in orange light. The user turned that down on 2027-01-01 ("can be more straight forward") and called the first part good. Don't bring it back.

## Rules

- Once per start, not on coming back to the app.
- The app loads under it. It waits for a first page to be there, and never the other way round.
- A touch, a link or a pressed notice ends it at once.
- Nothing comes up by itself while it covers the page: a keyboard and the look at a face or finger wait for its end.
- Where the system says to reduce motion, the finished word fades in, stands for a second and goes.
- The system's own start screen shows the bun in the same place, so there is no seam.
- No sound.

## Approaches

| Way                            |                                                                                                   |
| ------------------------------ | ------------------------------------------------------------------------------------------------- |
| **Drawn by each app** (chosen) | sharp everywhere, nothing added to the apps, and it can wait for the page; the maths exists twice |
| Lottie                         | one file, but a library in each app                                                               |
| Video                          | can't wait for the page or end early cleanly                                                      |

`export.mjs` writes the outlines for both apps, the bun for both start screens, and `poses.json`. Each app's tests hold its own maths against those poses, so the two can't drift apart.

On the iPhone Core Animation plays it, since the app is busiest while it starts. On Android it is drawn per picture and begins once Android's start screen is away.

## Not part of it

The Mac, TV and Windows apps, and the profile page itself.
