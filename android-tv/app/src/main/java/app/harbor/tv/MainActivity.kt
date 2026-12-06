package app.harbor.tv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            HarborTheme {
                BackHandler(enabled = model.stack.size > 1) { model.back() }
                when (val s = model.screen) {
                    Screen.Login -> LoginScreen(model)
                    Screen.Home -> HomeScreen(model)
                    is Screen.Detail -> DetailScreen(model, s)
                    is Screen.Play -> PlayerScreen(s)
                }
            }
        }
    }
}
