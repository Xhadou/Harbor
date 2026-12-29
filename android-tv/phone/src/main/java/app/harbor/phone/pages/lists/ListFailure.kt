package app.harbor.phone.pages.lists

import app.harbor.core.browse.BrowseFailure
import app.harbor.phone.look.Failure

fun BrowseFailure.shown(): Failure = when (this) {
    BrowseFailure.NoKey -> Failure.NoKey
    is BrowseFailure.Refused -> Failure.Refused(status)
    BrowseFailure.Unreachable -> Failure.Unreachable
}
