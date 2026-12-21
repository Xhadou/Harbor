/** Which shelf a game is on. */
type Category = "Action" | "Puzzle" | "Learning" | "Sports & Racing" | "Build & Cook" | "Clickers";

export type Game = { name: string; blurb: string; scratchId: number; cat: Category };

/**
 * Other people's Scratch projects. None may be named after, or built from the art or music of, a game or
 * character that belongs to someone else: check a project's credits and picture before adding it.
 */
export const GAMES: Game[] = [
  {
    name: "Burger Maker",
    blurb: "Stack the tastiest burger",
    scratchId: 650886217,
    cat: "Build & Cook",
  },
  { name: "Appel", blurb: "Jumpy apple platformer", scratchId: 60917032, cat: "Action" },
  { name: "Platformer!", blurb: "Run, jump and bounce", scratchId: 853110869, cat: "Action" },
  { name: "Rogue Knight", blurb: "Pixel knight adventure", scratchId: 437336918, cat: "Action" },
  { name: "2048", blurb: "Slide tiles, make big numbers", scratchId: 312722722, cat: "Puzzle" },
  { name: "Emoji Memory", blurb: "Find the emoji pairs", scratchId: 163456722, cat: "Puzzle" },
  { name: "Maze Game", blurb: "Find your way out", scratchId: 217898739, cat: "Puzzle" },
  { name: "Treasure Hunter", blurb: "A 3D maze adventure", scratchId: 214123473, cat: "Puzzle" },
  { name: "Tower Defense", blurb: "Stop the invaders", scratchId: 411210603, cat: "Puzzle" },
  { name: "Tower Defense 2", blurb: "Even bigger defenses", scratchId: 187139359, cat: "Puzzle" },
  { name: "Math Game", blurb: "Quick math challenges", scratchId: 621467787, cat: "Learning" },
  {
    name: "Rapid Multiplication",
    blurb: "Times tables, fast!",
    scratchId: 196194631,
    cat: "Learning",
  },
  { name: "Pixel Art Creator", blurb: "Draw with pixels", scratchId: 744659873, cat: "Learning" },
  { name: "Pixel Parkour", blurb: "Leap rooftop to rooftop", scratchId: 211393717, cat: "Action" },
  { name: "Parkour Pursuit", blurb: "Run, wall-jump, escape", scratchId: 297231510, cat: "Action" },
  { name: "Sky Ninja", blurb: "Slice through the clouds", scratchId: 234172040, cat: "Action" },
  {
    name: "Super Tic-Tac-Toe",
    blurb: "Tic-tac-toe, leveled up",
    scratchId: 902399095,
    cat: "Puzzle",
  },
  {
    name: "Solar System Sandbox",
    blurb: "Build your own planets",
    scratchId: 1020945768,
    cat: "Build & Cook",
  },
  { name: "Lines", blurb: "A calm drawing puzzle", scratchId: 237232045, cat: "Learning" },
  { name: "Planet Clicker", blurb: "Grow a whole planet", scratchId: 377874630, cat: "Clickers" },
  { name: "Money Clicker", blurb: "Tap your way to riches", scratchId: 208974963, cat: "Clickers" },
  {
    name: "Restaurant Tycoon",
    blurb: "Run your own restaurant",
    scratchId: 261028674,
    cat: "Build & Cook",
  },
  {
    name: "3D Ping Pong",
    blurb: "Table tennis in 3D",
    scratchId: 247987287,
    cat: "Sports & Racing",
  },
  { name: "Soccer Pong", blurb: "Soccer meets pong", scratchId: 184355332, cat: "Sports & Racing" },
  {
    name: "Nitro Racing",
    blurb: "Pedal to the metal",
    scratchId: 400349603,
    cat: "Sports & Racing",
  },
  {
    name: "Mini Golf",
    blurb: "Putt through silly courses",
    scratchId: 166369590,
    cat: "Sports & Racing",
  },
];

export type GameFilter = "All" | Category;

export const GAME_FILTERS: GameFilter[] = [
  "All",
  "Action",
  "Puzzle",
  "Learning",
  "Clickers",
  "Sports & Racing",
  "Build & Cook",
];

export const embedUrl = (id: number) => `https://scratch.mit.edu/projects/${id}/embed`;
export const thumbUrl = (id: number) =>
  `https://cdn2.scratch.mit.edu/get_image/project/${id}_480x360.png`;
