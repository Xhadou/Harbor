package app.harbor.phone.pages.lists

import androidx.compose.runtime.Composable
import app.harbor.phone.base.PersonRef
import app.harbor.phone.pages.Placeholder

@Composable
fun PersonPage(person: PersonRef) = Placeholder(person.name)
