import { useEffect, useMemo, useState } from "react";
import { useAuth } from "@/lib/auth";
import type { Meta } from "@/lib/cinemeta";
import { useDebridClients } from "@/lib/debrid/registry";
import { useSettings } from "@/lib/settings";
import { isPluginAddon } from "@/lib/streams/plugins";
import type { PlayEpisode } from "@/lib/view";
import { useAddons } from "@/views/play-picker/use-addons";
import { useAnimeAltTitles } from "@/views/play-picker/use-anime-alt-titles";
import { useImdbId } from "@/views/play-picker/use-imdb-id";
import { usePipelineResult } from "@/views/play-picker/use-pipeline-result";
import { usePreferredSeriesSource } from "@/views/play-picker/use-preferred-series-source";
import { useStreamIds } from "@/views/play-picker/use-stream-ids";

/** Long enough that a page merely passed through asks the addons for nothing. */
const DWELL_MS = 700;

type Target = { meta: Meta; episode: PlayEpisode | undefined };

/** Finds the sources for what Play would start while its title page is still being read, so that
 * pressing Play does not begin by waiting for the addons. */
export function TitleStreamPrefetch({ active, ...target }: Target & { active: boolean }) {
  const [armed, setArmed] = useState(false);

  useEffect(() => {
    if (!active || armed) return;
    const timer = window.setTimeout(() => setArmed(true), DWELL_MS);
    return () => window.clearTimeout(timer);
  }, [active, armed]);

  return armed ? <Fetch {...target} /> : null;
}

/** The picker's own lookup with nothing drawn, so both arrive at the same cached list. */
function Fetch({ meta, episode }: Target) {
  const { settings } = useSettings();
  const { authKey } = useAuth();
  const debrids = useDebridClients();
  const imdb = useImdbId(meta, settings.tmdbKey);
  const streamIds = useStreamIds(meta, episode, imdb.id);
  const { addons: installed } = useAddons(authKey, settings);
  const addons = useMemo(
    () =>
      installed ? installed.filter((a) => settings.pluginsBackground || !isPluginAddon(a)) : null,
    [installed, settings.pluginsBackground],
  );
  const animeTitles = useAnimeAltTitles(meta, episode?.sourceMetaId);
  const { lastSeriesSource } = usePreferredSeriesSource(meta, episode, settings.instantPlay);

  usePipelineResult({
    meta,
    episode,
    imdbId: imdb.id,
    imdbIdVerified: imdb.verified,
    streamIds,
    addons,
    debrids,
    settings,
    strictMode: settings.streamFilterLevel === "strict",
    filterDisabled: settings.streamFilterLevel === "off",
    animeTitles,
    preferredAddonId: lastSeriesSource?.addonId ?? null,
    prefetch: true,
  });

  return null;
}
