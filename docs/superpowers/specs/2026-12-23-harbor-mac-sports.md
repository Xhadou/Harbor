# Harbor for Mac, native: Sports

The Sports section of the released Mac app, in the native one. The released code is `src/views/sports.tsx`, `src/views/sports/`, `src/lib/sports/` and `src/views/live/match-detail-view.tsx`.

## What the released Mac edition shows

- **Where it is.** Sidebar item `sports` after Live TV, a tab that can be locked and hidden, a row in search. It is there when the profile has a TV playlist, or when "Show Sports without a TV provider" is on, and the notice has not been declined. Kids profiles don't have it.
- **The notice.** The first visit opens a page that says what Sports loads and from whom. Agreeing opens Sports; declining hides it and goes to Live TV. The answer stays on the Mac. Settings can show it again.
- **Settings › Advanced › Metadata.** Show Sports, Show Sports without a TV provider, Review Sports notice, the optional API-Sports key.
- **The page.** For you, Live now, Schedule, Explore sports, Hot Events; a lead story, sport chips, seven days each way, a league choice; rows for live, your teams, coming up, fight nights; esports.
- **An event.** Two sides: score, breakdown, reminder, sources, line-ups, statistics, standings, where to watch. Fields and cards (racing, golf, fighting): the running order or the fight card.
- **A league, a team, an athlete**, each with their own page.
- **Esports.** Matches, results, official channels, the teams with their rankings, tournaments with a page of their own, a choice of tournament and day, and the maps of Dota 2, League of Legends and VALORANT. Teams are followed in the same list as other sports' teams.

Built in the released code but reached from nowhere, so left out: the older hero, tabs, board states, favourites rail, fixture and team rows, league sections, team picker and "more" menu; the separate tennis scoreboard.

## How it is built

| Part                                                        | Where                                                                                                                         |
| ----------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| Leagues, groups, networks, venues, providers, esports games | `scripts/native-sports.mjs` writes `macos/Harbor/Lists/sports.json` from the released tables; `--check` says when they differ |
| Rules and data                                              | `HarborKit/Sports`                                                                                                            |
| Screens                                                     | `HarborUI/Sports`                                                                                                             |
| Comparisons                                                 | `scripts/native-sports-goldens.mjs` runs the released functions and writes the fixtures the Swift tests read                  |

Kept as released, so both apps read each other's: `harbor-sports-consent`, `harbor.sports.favourites.v1.<profile>`, `harbor.sports.reminders.v1.<profile>`, the added sources, and the settings `sportsLeagues`, `sportsShowOdds`, `sportsWithoutProvider`, `sportsApiKey`.

Requests go out as Harbor. Pictures are loaded when shown and never packed; a league, team or person without one gets its letters or a symbol.

Playing a channel opens Live TV's player, a source from an add-on opens the app's player.

## Order

1. The kit.
2. The page, the notice, sidebar, menu bar, search, Settings.
3. An event and a league.
4. Teams and athletes.
5. Racing, fighting, esports.
