package app.harbor.phone.pages.lists

import androidx.compose.runtime.Composable
import app.harbor.phone.base.SagaRef
import app.harbor.phone.pages.Placeholder

@Composable
fun SagaPage(saga: SagaRef) = Placeholder(saga.name)
