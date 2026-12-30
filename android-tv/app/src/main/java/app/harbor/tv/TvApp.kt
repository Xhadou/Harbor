package app.harbor.tv

import android.app.Application
import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.UsageFile
import app.harbor.core.usage.UsageKeeper
import app.harbor.core.usage.counted
import coil.ImageLoader
import coil.ImageLoaderFactory
import okhttp3.OkHttpClient

class TvApp : Application(), ImageLoaderFactory {
    /** What Harbor fetched on this TV. */
    val usage by lazy { UsageKeeper(UsageFile.of(this), Meter.shared) }
    /** What Harbor keeps on this TV, and what of it can go. */
    internal val storage by lazy { StorageDesk(this) }

    override fun onCreate() {
        super.onCreate()
        usage.follow(this)
    }

    /** The pictures of all pages. */
    override fun newImageLoader(): ImageLoader = ImageLoader.Builder(this)
        .okHttpClient { OkHttpClient.Builder().addInterceptor(ArtFallback()).counted(UsageBook.Kind.other).build() }
        .build()
}
