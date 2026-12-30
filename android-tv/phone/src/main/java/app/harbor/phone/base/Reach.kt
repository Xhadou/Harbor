package app.harbor.phone.base

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import kotlinx.coroutines.delay

/** Whether there is a network at all: what a page that couldn't be had says of it, and when it is asked for again. */
object Reach {
    var on by mutableStateOf(true)
        private set
    /** Wi-Fi or a cable, that nobody pays for by the gigabyte. */
    var free by mutableStateOf(true)
        private set
    /** Goes up when the network is back: pictures that couldn't be had are asked for again. */
    var returns by mutableIntStateOf(0)
        private set

    fun follow(context: Context) {
        val net = context.getSystemService(ConnectivityManager::class.java) ?: return
        val main = Handler(Looper.getMainLooper())
        fun take(c: NetworkCapabilities?) = main.post {
            val now = c?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
            free = now && c?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true
            if (now && !on) returns++
            on = now
        }
        take(net.activeNetwork?.let(net::getNetworkCapabilities))
        net.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, c: NetworkCapabilities) { take(c) }
            override fun onLost(network: Network) { take(null) }
        })
    }
}

/** Asks again for what failed when the network is back. The first moments of one often lead nowhere yet: up to three times. */
@Composable
fun AsksAgain(failed: Boolean, ask: () -> Unit) {
    val first = remember { Reach.returns }
    var asked by remember(Reach.returns) { mutableIntStateOf(0) }
    val again by rememberUpdatedState(ask)
    LaunchedEffect(failed, Reach.returns) {
        if (!failed || !Reach.on || Reach.returns == first || asked == 3) return@LaunchedEffect
        delay(asked * 3_000L)
        asked++
        again()
    }
}
