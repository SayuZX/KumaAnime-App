package app.kumaanime

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class NChatDevice(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "kumaanime.app/nchat_device")
    private val connectivity = context.getSystemService(ConnectivityManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var closed = false
    private val listener = object : ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) = changed()
        override fun onLost(network: Network) = changed()
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "network" -> result.success(network())
                "available" -> result.success(context.cacheDir.usableSpace)
                else -> result.notImplemented()
            }
        }
        connectivity?.registerDefaultNetworkCallback(listener)
    }

    private fun changed() {
        main.post { if (!closed) channel.invokeMethod("changed", null) }
    }

    @Suppress("DEPRECATION")
    private fun network(): String {
        val service = connectivity ?: return "unknown"
        val caps = service.getNetworkCapabilities(service.activeNetwork) ?: return "unknown"
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return "wifi"
        if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) return "unknown"
        val roaming = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)
        } else service.activeNetworkInfo?.isRoaming ?: return "cellular"
        return if (roaming) "roaming" else "mobile"
    }

    fun close() {
        closed = true
        connectivity?.unregisterNetworkCallback(listener)
        channel.setMethodCallHandler(null)
    }
}
