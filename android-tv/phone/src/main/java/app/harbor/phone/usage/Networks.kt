package app.harbor.phone.usage

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.net.InetAddress
import java.net.Socket

/**
 * Which connection goes over the mobile network. One that was made there stays there, also once Wi-Fi is back, so each is
 * told by its own address on this phone; one whose address no network owns up to (a VPN's end, IPv4 on an IPv6 network)
 * by the network that is in use.
 */
object Networks {
    private class Known(val mobile: Boolean?, val at: Set<InetAddress>)

    private val now = MutableStateFlow(false)
    /** What is asked for now goes over the mobile network. */
    val mobile: StateFlow<Boolean> = now.asStateFlow()
    @Volatile private var known: Map<Network, Known> = emptyMap()

    fun follow(context: Context) {
        val net = context.getSystemService(ConnectivityManager::class.java) ?: return
        fun set(n: Network, mobile: Boolean? = known[n]?.mobile, at: Set<InetAddress>? = known[n]?.at) = synchronized(this) { known = known + (n to Known(mobile, at.orEmpty())) }
        val every = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, c: NetworkCapabilities) = set(network, mobile = isMobile(c))
            override fun onLinkPropertiesChanged(network: Network, p: LinkProperties) = set(network, at = p.linkAddresses.mapTo(HashSet()) { it.address })
            override fun onLost(network: Network) = synchronized(this@Networks) { known = known - network }
        }
        // A phone may refuse one watcher more; then the network in use decides for all.
        runCatching { net.registerNetworkCallback(NetworkRequest.Builder().clearCapabilities().build(), every) }
        net.activeNetwork?.let(net::getNetworkCapabilities)?.let { now.value = isMobile(it) }
        runCatching {
            net.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onCapabilitiesChanged(network: Network, c: NetworkCapabilities) { now.value = isMobile(c) }
            })
        }
    }

    fun isMobile(s: Socket?): Boolean {
        val from = s?.localAddress
        return known.values.firstOrNull { from != null && from in it.at }?.mobile ?: now.value
    }

    /** A VPN names the networks it runs over. */
    private fun isMobile(c: NetworkCapabilities) =
        c.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) && !c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) && !c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
}
