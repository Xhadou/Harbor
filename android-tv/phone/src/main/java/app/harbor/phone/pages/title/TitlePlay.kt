package app.harbor.phone.pages.title

import app.harbor.core.titles.TitleState
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.tv.Video

/** The film, or the episode the page stands on. */
internal fun request(s: TitleState, desk: TitleDesk, v: Video?): SourcesRequest {
    val id = v?.id ?: s.meta.id
    return SourcesRequest(s.meta, id, v, desk.resumeMs(s, id))
}

/** `list`: to pick from, whatever the settings say of Play. */
internal fun Way.play(s: TitleState, desk: TitleDesk, v: Video?, list: Boolean = false) {
    val r = request(s, desk, v)
    if (list) sources = r else if (launches != null) launch(r) else sources = r.copy(auto = desk.plays(r))
}

/** Where the film or this episode was left, when it isn't finished and the profile goes on from there. */
internal fun TitleDesk.resumeMs(s: TitleState, videoId: String): Long? {
    val at = s.place?.state?.takeIf { flag("resumePlayback") } ?: return null
    return at.timeOffset.takeIf { it > 5_000 && (s.isMovie || at.video_id == null || at.video_id == videoId) }
}
