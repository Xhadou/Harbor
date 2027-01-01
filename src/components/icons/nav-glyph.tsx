import type { CSSProperties } from "react";
import bigPicture from "@/assets/nav-icons/bigPicture.svg?raw";
import sidebar from "@/assets/nav-icons/sidebar.svg?raw";
import addons from "@/assets/nav-icons/addons.svg?raw";
import anime from "@/assets/nav-icons/anime.svg?raw";
import calendar from "@/assets/nav-icons/calendar.svg?raw";
import catalogs from "@/assets/nav-icons/catalogs.svg?raw";
import collections from "@/assets/nav-icons/collections.svg?raw";
import download from "@/assets/nav-icons/download.svg?raw";
import explore from "@/assets/nav-icons/explore.svg?raw";
import guide from "@/assets/nav-icons/guide.svg?raw";
import home from "@/assets/nav-icons/home.svg?raw";
import kids from "@/assets/nav-icons/kids.svg?raw";
import plugins from "@/assets/nav-icons/plugins.svg?raw";
import library from "@/assets/nav-icons/library.svg?raw";
import livetv from "@/assets/nav-icons/livetv.svg?raw";
import movies from "@/assets/nav-icons/movies.svg?raw";
import playlist from "@/assets/nav-icons/playlist.svg?raw";
import search from "@/assets/nav-icons/search.svg?raw";
import settings from "@/assets/nav-icons/settings.svg?raw";
import sports from "@/assets/nav-icons/sports.svg?raw";
import tv from "@/assets/nav-icons/tv.svg?raw";

const GLYPHS = {
  bigPicture,
  sidebar,
  addons,
  anime,
  calendar,
  catalogs,
  collections,
  download,
  explore,
  guide,
  home,
  kids,
  plugins,
  library,
  livetv,
  movies,
  playlist,
  search,
  settings,
  sports,
  tv,
} as const;

export type NavGlyphName = keyof typeof GLYPHS;

export function NavGlyph({
  name,
  className,
  style,
}: {
  name: NavGlyphName;
  className?: string;
  style?: CSSProperties;
}) {
  return (
    <span
      aria-hidden
      style={style}
      className={`inline-flex shrink-0 select-none items-center justify-center [&>svg]:h-full [&>svg]:w-full [&>svg]:overflow-visible ${className ?? ""}`}
      dangerouslySetInnerHTML={{ __html: GLYPHS[name] }}
    />
  );
}
