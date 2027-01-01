import { forwardRef } from "react";
import { Circle, MonitorPlay, Scaling, type LucideIcon } from "lucide-react";
import paths from "@/assets/loaf-icons.json";
import { SETTINGS_ICON_FILE } from "./settings-icon-map";

// A play button and a link to playback settings have different silhouettes.
const destinations: Partial<Record<string, keyof typeof paths>> = {
  AccountSetup: "account",
  InputDevices: "controllers",
  HelpAbout: "about",
  Rocket: "general",
  UserRound: "account",
  Users: "profiles",
  Library: "library",
  CircleUser: "account",
  ListVideo: "vod",
  BookMarked: "watchlist",
  RefreshCw: "trackers",
  Clapperboard: "movies",
  Relay: "relay",
  Waypoints: "sources",
  Filter: "streamFilters",
  Share2: "p2p",
  Puzzle: "plugins",
  Languages: "languages",
  Captions: "subtitles",
  Play: "playback",
  Gauge: "mpv",
  Sparkles: "motion",
  Wand2: "shaders",
  LayoutDashboard: "playerLayout",
  Keyboard: "shortcuts",
  Gamepad2: "controllers",
  Palette: "appearance",
  BadgeCheck: "badges",
  Trophy: "awardIcons",
  Webhook: "webhooks",
  Bug: "bug",
  Heart: "support",
  Scale: "licenses",
  Shapes: "icons",
  SmartphoneNfc: "remotes",
  Tv: "shows",
  MonitorPlay: "bigPicture",
  HardDrive: "storage",
  Activity: "trackers",
  ArrowUpCircle: "updates",
  SlidersHorizontal: "advanced",
  House: "home",
  Download: "downloads",
  LayoutGrid: "catalogs",
  Layers: "collections",
  PlayStart: "playback",
  SavedLibrary: "library",
  Server: "sources",
  TorrentEngine: "p2p",
  Film: "movies",
  Info: "about",
  AppInterface: "playerLayout",
  AppLanguage: "languages",
  AppWindow: "desktop",
  ArrowDownUp: "sort",
  AudioLines: "waves",
  BadgeRules: "guide",
  Cast: "cast",
  Code: "code",
  Contrast: "contrast",
  Cpu: "cpu",
  Database: "storage",
  DiscoverySearch: "search",
  Eye: "eye",
  FastForward: "fast",
  FileCode: "code",
  FileText: "document",
  FileVideo: "movies",
  Image: "photo",
  Joystick: "controllers",
  KeyboardBehavior: "shortcuts",
  Lock: "lock",
  LogoIdentity: "icons",
  MonitorCog: "desktop",
  MousePointerClick: "pointer",
  NotificationRules: "bell",
  OnscreenControls: "playerLayout",
  Package: "plugins",
  RectangleHorizontal: "aspect",
  RelaySettings: "advanced",
  Rss: "live",
  ScanEye: "eye",
  Send: "send",
  Shield: "shield",
  SkipForward: "skip",
  SourcePreferences: "streamFilters",
  SubtitleLanguages: "languages",
  SubtitleStyle: "textStyle",
  Sun: "sun",
  Timer: "timer",
  TorrentServer: "sources",
  Trash2: "trash",
  TvAppearance: "appearance",
  TvPlayback: "playback",
  Volume2: "audio",
  Waves: "waves",
  Wifi: "wifi",
  Wrench: "advanced",
};

const actions: Partial<Record<string, keyof typeof paths>> = {
  Activity: "usage",
  AlertCircle: "warning",
  AlertTriangle: "warning",
  ArrowDownToLine: "downloads",
  ArrowLeft: "back",
  ArrowLeftRight: "switchProfile",
  ArrowUpDown: "sort",
  ArrowUpRight: "external",
  Award: "awardIcons",
  Bell: "bell",
  Bookmark: "watchlist",
  Camera: "photo",
  Check: "check",
  ChevronDown: "down",
  ChevronLeft: "previous",
  ChevronRight: "forward",
  ChevronUp: "up",
  ClipboardCopy: "copy",
  Clock: "history",
  Clock3: "history",
  Cloud: "cloud",
  Code2: "code",
  Copy: "copy",
  ExternalLink: "external",
  EyeOff: "hidden",
  FileCode2: "code",
  FileDown: "downloads",
  Folder: "folder",
  FolderOpen: "folder",
  Globe: "languages",
  GripVertical: "drag",
  History: "history",
  Images: "photo",
  ImagePlus: "photo",
  Key: "metadata",
  KeyRound: "metadata",
  Layers: "collections",
  Link2: "link",
  LogIn: "login",
  LogOut: "logout",
  Mail: "mail",
  Minus: "minus",
  Monitor: "desktop",
  MousePointer2: "pointer",
  Network: "p2p",
  PackageOpen: "plugins",
  PenLine: "edit",
  Pencil: "edit",
  PencilLine: "edit",
  Play: "play",
  PlayCircle: "playback",
  Plus: "add",
  RefreshCw: "refresh",
  RotateCcw: "reset",
  ScanEye: "eye",
  Search: "search",
  Settings2: "advanced",
  ShieldCheck: "shield",
  ShieldAlert: "warning",
  Smartphone: "phone",
  Trash: "trash",
  Unlock: "unlock",
  Upload: "upload",
  UserPlus: "addProfile",
  User: "account",
  X: "close",
};

const RAW = import.meta.glob("../../assets/settings-icons/*.svg", {
  eager: true,
  query: "?raw",
  import: "default",
}) as Record<string, string>;

// The settings icons with no drawing of their own in assets/settings-icons. They are named
// here, not looked up in lucide's whole table, because that table is all 1,500 icons and it
// was landing in the launch script. tests/settings-icon-fallbacks.test.mjs keeps this in step.
const FALLBACK: Record<string, LucideIcon> = { MonitorPlay, Scaling };

const BY_FILE: Record<string, string> = {};
for (const [path, body] of Object.entries(RAW)) {
  const file = path.slice(path.lastIndexOf("/") + 1).replace(/\.svg$/, "");
  BY_FILE[file] = body;
}

export type SetIconProps = {
  size?: number | string;
  strokeWidth?: number | string;
  className?: string;
  fill?: string;
  color?: string;
  absoluteStrokeWidth?: boolean;
};

function markup(body: string, size: number, strokeWidth?: number | string, fill?: string): string {
  let out = body
    .replace(/<\?xml[^>]*\?>/i, "")
    .replace(/\swidth="[^"]*"/i, ` width="${size}"`)
    .replace(/\sheight="[^"]*"/i, ` height="${size}"`);
  if (strokeWidth !== undefined) {
    out = out.replace(/\sstroke-width="[^"]*"/i, ` stroke-width="${strokeWidth}"`);
  }
  if (fill !== undefined) {
    out = out.replace(/\sfill="[^"]*"/i, ` fill="${fill}"`);
  }
  return out;
}

export function SetIcon({
  name,
  size = 20,
  strokeWidth = 1.7,
  navigation = false,
  className,
  fill,
  color,
}: SetIconProps & { name: string; navigation?: boolean }) {
  const px = typeof size === "string" ? parseFloat(size) || 20 : size;
  const key = navigation ? destinations[name] : (actions[name] ?? destinations[name]);
  if (key) {
    return (
      <svg
        aria-hidden
        width={px}
        height={px}
        className={className}
        color={color}
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth={strokeWidth}
        strokeLinecap="round"
        strokeLinejoin="round"
      >
        <path d={paths[key]} />
      </svg>
    );
  }
  const file = SETTINGS_ICON_FILE[name];
  const body = file ? BY_FILE[file] : undefined;
  if (!body) {
    const Fallback = FALLBACK[name] ?? Circle;
    return (
      <Fallback
        size={px}
        strokeWidth={strokeWidth}
        className={className}
        fill={fill}
        color={color}
      />
    );
  }
  return (
    <span
      aria-hidden
      className={`inline-flex shrink-0 items-center justify-center [&>svg]:block ${className ?? ""}`}
      style={{ width: px, height: px, color }}
      dangerouslySetInnerHTML={{ __html: markup(body, px, strokeWidth, fill) }}
    />
  );
}

export function setIconComponent(name: string): LucideIcon {
  const Icon = forwardRef<SVGSVGElement, SetIconProps>((props, _ref) => (
    <SetIcon name={name} {...props} />
  ));
  Icon.displayName = name;
  return Icon as unknown as LucideIcon;
}
