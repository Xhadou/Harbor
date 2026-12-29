package app.harbor.phone.pages.discover

import androidx.compose.runtime.Composable
import app.harbor.core.data.Brand
import app.harbor.phone.pages.Placeholder

@Composable
fun BrandsPage(kind: Brand.Kind) = Placeholder(kind.name)
