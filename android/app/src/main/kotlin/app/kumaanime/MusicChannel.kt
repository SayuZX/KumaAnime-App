package app.kumaanime

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import kotlin.math.roundToInt

/** The visible WebView owns playback and system audio focus. */
internal class MusicChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val context = activity.applicationContext
    private val lifecycle = (activity as LifecycleOwner).lifecycle
    private val methods = MethodChannel(messenger, "app.kumaanime/music")
    private val events = EventChannel(messenger, "app.kumaanime/music/events")
    private val handler = Handler(Looper.getMainLooper())
    private val volumeEvents = EventChannel(messenger, "app.kumaanime/music/volume")
    private val volume = MusicDeviceVolume(context, handler)
    private val audio = context.getSystemService(AudioManager::class.java)
    private val connectivity = context.getSystemService(ConnectivityManager::class.java)
    private var sink: EventChannel.EventSink? = null
    private var focus: MusicFocus? = null
    private val visibility = LifecycleEventObserver { _, event ->
        if (event == Lifecycle.Event.ON_PAUSE) focus?.interrupt()
    }
    private val changes = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                handler.post {
                    connectivity?.let { reportNetwork(it.getNetworkCapabilities(it.activeNetwork)) }
                }
            }
        }

        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
            handler.post {
                if (network == connectivity?.activeNetwork) reportNetwork(capabilities)
            }
        }

        override fun onLost(network: Network) {
            handler.post {
                if (connectivity?.activeNetwork == null) reportNetwork(null)
            }
        }
    }

    init {
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
        volumeEvents.setStreamHandler(volume)
        lifecycle.addObserver(visibility)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setDeviceVolume" -> {
                val value = call.arguments as? Double
                if (value == null || value !in 0.0..1.0 || !volume.set(value)) {
                    return result.error("music_volume", "Volume unavailable", null)
                }
            }
            "signingCertificateSha1" -> {
                val fingerprint = signingCertificateSha1()
                    ?: return result.error("music_identity", "Signing certificate unavailable", null)
                return result.success(fingerprint)
            }
            "acquireFocus", "releaseFocus" -> {
                val data = call.arguments as? Map<*, *>
                    ?: return result.error("music_invalid", "Missing focus arguments", null)
                val request = (data["request"] as? Number)?.toLong()
                    ?: return result.error("music_invalid", "Missing playback request", null)
                if (call.method == "releaseFocus") {
                    if (focus?.request == request) releaseFocus()
                } else {
                    val pauseOnDisconnect = data["pauseOnDisconnect"] as? Boolean
                        ?: return result.error("music_invalid", "Missing headset preference", null)
                    if (sink == null || !lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) ||
                        activity.isInPictureInPictureMode || audio?.mode != AudioManager.MODE_NORMAL) {
                        return result.error("music_focus", "Audio focus unavailable", null)
                    }
                    if (focus?.request != request || focus?.pauseOnDisconnect != pauseOnDisconnect) {
                        releaseFocus()
                        focus = MusicFocus(request, pauseOnDisconnect)
                    }
                }
            }
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    @Suppress("DEPRECATION")
    private fun signingCertificateSha1(): String? {
        val manager = context.packageManager
        val name = context.packageName
        val signer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            manager.getPackageInfo(name, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners?.firstOrNull()
        } else {
            manager.getPackageInfo(name, PackageManager.GET_SIGNATURES).signatures?.firstOrNull()
        } ?: return null
        return MessageDigest.getInstance("SHA-1").digest(signer.toByteArray())
            .joinToString("") { "%02X".format(it) }
    }

    // Chromium's AudioFocusDelegate already requests and abandons focus. A second
    // AudioManager request here would interrupt that very same WebView.
    private inner class MusicFocus(val request: Long, val pauseOnDisconnect: Boolean) : BroadcastReceiver() {
        private var stopModeListener: (() -> Unit)? = null

        init {
            if (pauseOnDisconnect) {
                ContextCompat.registerReceiver(
                    context, this, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
                    ContextCompat.RECEIVER_NOT_EXPORTED
                )
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && audio != null) {
                val listener = AudioManager.OnModeChangedListener { mode ->
                    if (mode != AudioManager.MODE_NORMAL) interrupt()
                }
                audio.addOnModeChangedListener(context.mainExecutor, listener)
                stopModeListener = { audio.removeOnModeChangedListener(listener) }
            }
        }

        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) interrupt("disconnected")
        }

        fun interrupt(reason: String = "interruptionBegan") {
            if (focus !== this) return
            releaseFocus()
            sink?.success(mapOf("request" to request, "youtubeCommand" to reason))
        }

        fun close() {
            if (pauseOnDisconnect) context.unregisterReceiver(this)
            stopModeListener?.invoke()
        }
    }

    private fun releaseFocus() {
        val current = focus ?: return
        focus = null
        current.close()
    }

    private fun reportNetwork(capabilities: NetworkCapabilities?) {
        sink?.success(mapOf(
            "online" to (capabilities?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true),
            "wifi" to (capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true),
            "metered" to (capabilities?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == false)
        ))
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        connectivity?.let { manager ->
            manager.registerDefaultNetworkCallback(changes)
            reportNetwork(manager.getNetworkCapabilities(manager.activeNetwork))
        }
    }

    override fun onCancel(arguments: Any?) {
        releaseFocus()
        if (sink != null) connectivity?.unregisterNetworkCallback(changes)
        sink = null
    }

    fun dispose() {
        lifecycle.removeObserver(visibility)
        onCancel(null)
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        volumeEvents.setStreamHandler(null)
        volume.onCancel(null)
    }
}

private class MusicDeviceVolume(private val context: Context, handler: Handler) :
    ContentObserver(handler), EventChannel.StreamHandler {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val stream = AudioManager.STREAM_MUSIC
    private var sink: EventChannel.EventSink? = null
    private var last = -1

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val manager = audio
        if (manager == null || manager.isVolumeFixed || manager.getStreamMaxVolume(stream) <= 0) {
            events.endOfStream()
            return
        }
        sink = events
        last = -1
        context.contentResolver.registerContentObserver(Settings.System.CONTENT_URI, true, this)
        onChange(false)
    }

    override fun onCancel(arguments: Any?) {
        if (sink != null) context.contentResolver.unregisterContentObserver(this)
        sink = null
    }

    override fun onChange(selfChange: Boolean) {
        val manager = audio ?: return
        val current = manager.getStreamVolume(stream)
        if (last != current) {
            last = current
            sink?.success(current.toDouble() / manager.getStreamMaxVolume(stream).coerceAtLeast(1))
        }
    }

    fun set(fraction: Double): Boolean {
        val manager = audio ?: return false
        if (manager.isVolumeFixed || sink == null) return false
        val index = (manager.getStreamMaxVolume(stream) * fraction).roundToInt()
        return try {
            if (index != last) manager.setStreamVolume(stream, index, 0)
            onChange(false)
            true
        } catch (_: SecurityException) {
            false
        }
    }
}
