package app.harbor.phone.pages.title

import app.harbor.phone.base.SourcesRequest
import app.harbor.tv.Meta

/*
 * What a title's page has from the app's other pages. Each has a part that does nothing, for an app
 * without them; whoever makes the real one puts it into the profile's `AppTitleDesk`.
 */

/** The sources a profile played from before. */
interface PlayedSources {
    /** This very film or episode was played from one that is remembered. */
    fun played(request: SourcesRequest): Boolean
    /** The episode's season keeps to one. */
    fun season(request: SourcesRequest): Boolean
}

/** The profile's collections, for a film series kept as one. */
interface SagaKeeper {
    fun has(name: String): Boolean
    fun keep(name: String, films: List<Meta>)
}
