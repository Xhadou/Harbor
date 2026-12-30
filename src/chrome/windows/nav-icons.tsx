import {
  ArrowDownCircle,
  Bell,
  BookText,
  Bug,
  Calendar,
  Captions,
  ChartPie,
  Circle,
  CircleEllipsis,
  CircleUserRound,
  Cog,
  Compass,
  Film,
  Filter,
  Gamepad2,
  Globe,
  HardDrive,
  Heart,
  House,
  Keyboard,
  Layers,
  LayoutGrid,
  LayoutPanelTop,
  Library,
  ListChecks,
  ListVideo,
  Network,
  Palette,
  Popcorn,
  Puzzle,
  Radio,
  RadioTower,
  RectangleHorizontal,
  RefreshCw,
  Server,
  Settings,
  SlidersHorizontal,
  SquarePlay,
  Tag,
  Blocks,
  Trophy,
  TvMinimal,
  Volleyball,
  WandSparkles,
  type LucideIcon,
} from "lucide-react";
import animeMark from "@/assets/service-logos/anime-flaticon.png";

/** The mark the Mac's sidebar draws for Anime too; it is an artwork, not one of the set. */
export const ANIME_SYMBOL = "harbor.anime";

/**
 * The page names a row's icon by its SF Symbol, which only Apple's systems may show. Each has
 * its nearest drawing in Lucide here (ISC, credited in Settings > Licences).
 */
export const SHELL_ICONS: Readonly<Record<string, LucideIcon>> = {
  house: House,
  safari: Compass,
  "square.grid.2x2": LayoutGrid,
  "puzzlepiece.extension": Blocks,
  puzzlepiece: Puzzle,
  film: Film,
  tv: TvMinimal,
  popcorn: Popcorn,
  "dot.radiowaves.left.and.right": Radio,
  sportscourt: Volleyball,
  "play.rectangle.on.rectangle": ListVideo,
  calendar: Calendar,
  "chart.pie": ChartPie,
  "books.vertical": Library,
  "rectangle.stack": Layers,
  "arrow.down.circle": ArrowDownCircle,
  gearshape: Settings,
  gamecontroller: Gamepad2,
  "ellipsis.circle": CircleEllipsis,
  circle: Circle,
  "play.rectangle": SquarePlay,
  globe: Globe,
  "server.rack": Server,
  paintpalette: Palette,
  keyboard: Keyboard,
  checklist: ListChecks,
  "person.crop.circle": CircleUserRound,
  "arrow.triangle.2.circlepath": RefreshCw,
  "antenna.radiowaves.left.and.right": RadioTower,
  "slider.horizontal.3": SlidersHorizontal,
  "wand.and.stars": WandSparkles,
  "captions.bubble": Captions,
  "line.3.horizontal.decrease.circle": Filter,
  "point.3.connected.trianglepath.dotted": Network,
  "rectangle.3.group": LayoutPanelTop,
  tag: Tag,
  trophy: Trophy,
  "av.remote": Gamepad2,
  "rectangle.inset.filled": RectangleHorizontal,
  internaldrive: HardDrive,
  "bell.badge": Bell,
  "gearshape.2": Cog,
  ladybug: Bug,
  heart: Heart,
  "doc.text": BookText,
};

export function ShellIcon({ symbol }: { symbol: string }) {
  if (symbol === ANIME_SYMBOL) {
    return (
      <span
        aria-hidden
        className="shell-row-mark"
        style={{ maskImage: `url(${animeMark})`, WebkitMaskImage: `url(${animeMark})` }}
      />
    );
  }
  const Icon = SHELL_ICONS[symbol] ?? Circle;
  return <Icon aria-hidden size={20} strokeWidth={1.6} />;
}
