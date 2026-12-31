package app.kumaanime

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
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
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import kotlin.math.roundToInt

/** The shared audio_service engine can outlive, or temporarily have no, Activity. */
internal class MusicChannel : FlutterPlugin, ActivityAware {
    private var bridge: MusicBridge? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        bridge = MusicBridge(binding.applicationContext, binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        bridge?.dispose()
        bridge = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        bridge?.activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        bridge?.activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()
}

/** YouTube Music owns decoding and OS focus. Nova only watches for interruptions. */
private class MusicBridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    var activity: Activity? = null
    private val methods = MethodChannel(messenger, "app.kumaanime/music")
    private val events = EventChannel(messenger, "app.kumaanime/music/events")
    private val handler = Handler(Looper.getMainLooper())
    private val volumeEvents = EventChannel(messenger, "app.kumaanime/music/volume")
    private val volume = MusicDeviceVolume(context, handler)
    private val audio = context.getSystemService(AudioManager::class.java)
    private val connectivity = context.getSystemService(ConnectivityManager::class.java)
    private var sink: EventChannel.EventSink? = null
    private var focus: MusicFocus? = null
    private var remote: YoutubeMusicSession? = null
    private val videoIdPattern = Regex("[A-Za-z0-9_-]{11}")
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
            "acquireFocus", "releaseFocus", "connectMusic", "playMusic", "pauseMusic",
            "seekMusic", "closeMusic", "openMusic" -> return playbackCommand(call, result)
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun integer(value: Any?): Long? = when (value) {
        is Int -> value.toLong()
        is Long -> value
        else -> null
    }

    private fun playbackCommand(call: MethodCall, result: MethodChannel.Result) {
        val data = call.arguments as? Map<*, *>
            ?: return result.error("music_invalid", "Missing playback arguments", null)
        val request = integer(data["request"])
            ?: return result.error("music_invalid", "Missing playback request", null)
        val session = remote?.takeIf { it.request == request }
        when (call.method) {
            "acquireFocus" -> {
                if (sink == null || !canStartMusic()) {
                    return result.error("music_focus", "Audio focus unavailable", null)
                }
                if (session == null) closeRemote()
                if (focus?.request != request) {
                    releaseFocus()
                    focus = MusicFocus(request)
                }
            }
            "releaseFocus" -> if (focus?.request == request) {
                session?.pause()
                releaseFocus()
            }
            "connectMusic", "openMusic" -> {
                val videoId = data["videoId"] as? String
                if (videoId == null || !videoIdPattern.matches(videoId)) {
                    return result.error("music_invalid", "Invalid music video ID", null)
                }
                if (focus?.request != request || !canStartMusic()) {
                    return result.error("music_focus", "Audio focus unavailable", null)
                }
                closeRemote()
                if (call.method == "openMusic") {
                    if (!openMusic(videoId)) return result.error("music_unavailable", "No YouTube Music handler", null)
                    return result.success(null)
                }
                val next = YoutubeMusicSession(context, handler, request, videoId, ::isVisible) { sink?.success(it) }
                remote = next
                return next.connect(result)
            }
            "closeMusic" -> if (session != null) closeRemote()
            else -> {
                if (session == null) return result.error("music_invalid", "Inactive music request", null)
                val accepted = when (call.method) {
                    "playMusic" -> focus?.request == request && session.play()
                    "pauseMusic" -> return session.pause(result)
                    else -> {
                        val position = integer(data["milliseconds"])
                        if (position == null || position < 0) {
                            return result.error("music_invalid", "Invalid seek position", null)
                        }
                        session.seek(position)
                    }
                }
                if (!accepted) return result.error("music_unavailable", "Music control unavailable", null)
            }
        }
        result.success(null)
    }

    private fun canStartMusic() = audio?.mode == AudioManager.MODE_NORMAL

    private fun isVisible() = (activity as? LifecycleOwner)?.lifecycle?.currentState
        ?.isAtLeast(Lifecycle.State.STARTED) == true

    private fun openMusic(videoId: String): Boolean {
        val activity = activity ?: return false
        val lifecycle = (activity as? LifecycleOwner)?.lifecycle ?: return false
        if (!lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) || activity.isInPictureInPictureMode) {
            return false
        }
        val intent = Intent(Intent.ACTION_VIEW, YoutubeMusicSession.watchUri(videoId))
        // Prefer the official app even when Android routes HTTPS links to a browser.
        fun launch(): Boolean = try {
            activity.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
        intent.setPackage(YoutubeMusicSession.PACKAGE)
        if (launch()) return true
        intent.setPackage(null)
        return launch()
    }

    private fun closeRemote() {
        remote?.close()
        remote = null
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

    private inner class MusicFocus(val request: Long) {
        private var stopModeListener: (() -> Unit)? = null

        init {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && audio != null) {
                val listener = AudioManager.OnModeChangedListener { mode ->
                    if (mode != AudioManager.MODE_NORMAL) interrupt()
                }
                audio.addOnModeChangedListener(context.mainExecutor, listener)
                stopModeListener = { audio.removeOnModeChangedListener(listener) }
            }
        }

        private fun interrupt() {
            if (focus !== this) return
            remote?.takeIf { it.request == request }?.pause()
            releaseFocus()
            sink?.success(mapOf("request" to request, "youtubeCommand" to "interruptionBegan"))
        }

        fun close() {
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
        closeRemote()
        releaseFocus()
        if (sink != null) connectivity?.unregisterNetworkCallback(changes)
        sink = null
    }

    fun dispose() {
        activity = null
        onCancel(null)
        handler.removeCallbacksAndMessages(null)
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
