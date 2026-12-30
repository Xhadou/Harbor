package app.harbor.tv

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import okhttp3.OkHttpClient

class TvApp : Application(), ImageLoaderFactory {
    /** The pictures of all pages. */
    override fun newImageLoader(): ImageLoader = ImageLoader.Builder(this)
        .okHttpClient { OkHttpClient.Builder().addInterceptor(ArtFallback()).build() }
        .build()
}
