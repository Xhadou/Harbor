/** Which shelf a game is on. */
type Category = "Action" | "Puzzle" | "Learning" | "Sports & Racing" | "Build & Cook" | "Clickers";

export type Game = { name: string; blurb: string; scratchId: number; cat: Category };

export const GAMES: Game[] = [
  {
    name: "Paper Minecraft",
    blurb: "Build and explore in 2D",
    scratchId: 10128407,
    cat: "Build & Cook",
  },
  {
    name: "Miner Cat",
    blurb: "Dig deep, collect it all",
    scratchId: 336338957,
    cat: "Build & Cook",
  },
  {
    name: "Burger Maker",
    blurb: "Stack the tastiest burger",
    scratchId: 650886217,
    cat: "Build & Cook",
  },
  { name: "Appel", blurb: "Jumpy apple platformer", scratchId: 60917032, cat: "Action" },
  { name: "Platformer!", blurb: "Run, jump and bounce", scratchId: 853110869, cat: "Action" },
  {
    name: "Geometry Dash Wave",
    blurb: "Ride the wave, dodge spikes",
    scratchId: 728467856,
    cat: "Action",
  },
  { name: "Flappy Bird", blurb: "Flap between the pipes", scratchId: 195385320, cat: "Action" },
  { name: "Crossy Road", blurb: "Hop across safely", scratchId: 230324399, cat: "Action" },
  { name: "Getting Over It", blurb: "Climb up. Don't fall!", scratchId: 389464290, cat: "Action" },
  { name: "Rogue Knight", blurb: "Pixel knight adventure", scratchId: 437336918, cat: "Action" },
  { name: "Pacman Platformer", blurb: "Chomp and jump", scratchId: 273440163, cat: "Action" },
  { name: "Space Shooter", blurb: "Blast through space", scratchId: 562520973, cat: "Action" },
  { name: "Dino Runner", blurb: "The no-internet dinosaur", scratchId: 318868094, cat: "Action" },
  {
    name: "Dino Game Remastered",
    blurb: "Jump the cactuses, fancy",
    scratchId: 339875080,
    cat: "Action",
  },
  { name: "Tetris", blurb: "Stack the falling blocks", scratchId: 469540467, cat: "Puzzle" },
  { name: "2048", blurb: "Slide tiles, make big numbers", scratchId: 312722722, cat: "Puzzle" },
  { name: "Mini Pacman", blurb: "Eat dots, dodge ghosts", scratchId: 164237855, cat: "Puzzle" },
  { name: "Connect 4", blurb: "Four in a row wins", scratchId: 235787333, cat: "Puzzle" },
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
  { name: "Typing Game", blurb: "Type words like a pro", scratchId: 219477156, cat: "Learning" },
  { name: "Piano", blurb: "Play real songs", scratchId: 409714793, cat: "Learning" },
  { name: "Pixel Art Creator", blurb: "Draw with pixels", scratchId: 744659873, cat: "Learning" },
  { name: "Minecraft Obby", blurb: "Hop the tricky blocks", scratchId: 320275826, cat: "Action" },
  { name: "Pixel Parkour", blurb: "Leap rooftop to rooftop", scratchId: 211393717, cat: "Action" },
  { name: "Parkour Pursuit", blurb: "Run, wall-jump, escape", scratchId: 297231510, cat: "Action" },
  { name: "Sky Ninja", blurb: "Slice through the clouds", scratchId: 234172040, cat: "Action" },
  { name: "Asteroids", blurb: "Zap the space rocks", scratchId: 795338000, cat: "Action" },
  { name: "Frogger", blurb: "Help the frog cross", scratchId: 411129427, cat: "Action" },
  { name: "Jetpack Joyride", blurb: "Blast off and dodge", scratchId: 177334143, cat: "Action" },
  { name: "Snake", blurb: "Eat apples, grow long", scratchId: 407329986, cat: "Puzzle" },
  { name: "Pong", blurb: "The original paddle battle", scratchId: 244698177, cat: "Puzzle" },
  { name: "Breakout", blurb: "Smash all the bricks", scratchId: 580704486, cat: "Puzzle" },
  { name: "Minesweeper", blurb: "Clear the field carefully", scratchId: 199047441, cat: "Puzzle" },
  {
    name: "Super Tic-Tac-Toe",
    blurb: "Tic-tac-toe, leveled up",
    scratchId: 902399095,
    cat: "Puzzle",
  },
  { name: "Wordle", blurb: "Guess the secret word", scratchId: 639908378, cat: "Learning" },
  {
    name: "Solar System Sandbox",
    blurb: "Build your own planets",
    scratchId: 1020945768,
    cat: "Learning",
  },
  { name: "Lines", blurb: "A calm drawing puzzle", scratchId: 237232045, cat: "Learning" },
  { name: "Planet Clicker", blurb: "Grow a whole planet", scratchId: 377874630, cat: "Clickers" },
  { name: "Cookie Clicker", blurb: "Bake ALL the cookies", scratchId: 930655286, cat: "Clickers" },
  { name: "Money Clicker", blurb: "Tap your way to riches", scratchId: 208974963, cat: "Clickers" },
  {
    name: "Restaurant Tycoon",
    blurb: "Run your own restaurant",
    scratchId: 261028674,
    cat: "Clickers",
  },
  {
    name: "3D Ping Pong",
    blurb: "Table tennis in 3D",
    scratchId: 247987287,
    cat: "Sports & Racing",
  },
  { name: "3D Tennis", blurb: "Serve and smash", scratchId: 520716879, cat: "Sports & Racing" },
  {
    name: "Head Soccer",
    blurb: "Big-head soccer showdown",
    scratchId: 474230268,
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
