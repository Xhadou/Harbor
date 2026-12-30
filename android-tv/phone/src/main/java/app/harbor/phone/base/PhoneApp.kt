package app.harbor.phone.base

import android.app.Application
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.counted
import app.harbor.phone.usage.UsageDesk
import app.harbor.tv.ArtFallback
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.decode.SvgDecoder
import coil.disk.DiskCache
import coil.memory.MemoryCache
import java.util.concurrent.TimeUnit
import okhttp3.OkHttpClient

class PhoneApp : Application(), ImageLoaderFactory {
    override fun onCreate() {
        super.onCreate()
        Speech.begin(this)
        Reach.follow(this)
        UsageDesk.begin(this)
    }

    /** The pictures of all pages. */
    override fun newImageLoader(): ImageLoader = ImageLoader.Builder(this)
        .components { add(SvgDecoder.Factory()); add(DataPictures) }
        .okHttpClient { Standins.join(OkHttpClient.Builder().addInterceptor(ArtFallback())).connectTimeout(12, TimeUnit.SECONDS).readTimeout(20, TimeUnit.SECONDS).counted(UsageBook.Kind.other).build() }
        .memoryCache { MemoryCache.Builder(this).maxSizePercent(0.25).build() }
        .diskCache { DiskCache.Builder().directory(cacheDir.resolve("pictures")).maxSizeBytes(400L shl 20).build() }
        // An addon's server may forbid keeping a poster for no reason; it is the same one tomorrow.
        .respectCacheHeaders(false)
        .build()
}
