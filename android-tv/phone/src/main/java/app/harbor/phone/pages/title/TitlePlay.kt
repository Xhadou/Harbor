package app.harbor.phone.pages.title

import app.harbor.core.titles.TitleState
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.tv.Video

/** The film, or the episode the page stands on. */
internal fun request(s: TitleState, v: Video?): SourcesRequest {
    val id = v?.id ?: s.meta.id
    return SourcesRequest(s.meta, id, v, s.resumeMs(id))
}

/** `list`: to pick from, whatever the settings say of Play. */
internal fun Way.play(s: TitleState, desk: TitleDesk, v: Video?, list: Boolean = false) {
    val request = request(s, v)
    if (list) sources = request else if (launches != null) launch(request) else sources = request.copy(auto = playsBy(desk::flag))
}

/** Where the film or this episode was left, when it isn't finished. */
internal fun TitleState.resumeMs(videoId: String): Long? {
    val s = place?.state ?: return null
    return s.timeOffset.takeIf { it > 5_000 && (isMovie || s.video_id == null || s.video_id == videoId) }
}
