package app.harbor.phone.base

import android.net.Uri
import android.util.Base64
import coil.ImageLoader
import coil.decode.DataSource
import coil.decode.ImageSource
import coil.fetch.Fetcher
import coil.fetch.SourceResult
import coil.request.Options
import okio.Buffer

/** A picture written out in its own address ("data:image/…;base64,"), as a collection's cover is kept. */
object DataPictures : Fetcher.Factory<Uri> {
    override fun create(data: Uri, options: Options, imageLoader: ImageLoader): Fetcher? {
        if (data.scheme != "data") return null
        return Fetcher {
            val bytes = Base64.decode(data.toString().substringAfter("base64,"), Base64.DEFAULT)
            SourceResult(ImageSource(Buffer().write(bytes), options.context), null, DataSource.MEMORY)
        }
    }
}
