package app.kumaanime

import android.app.Activity
import android.content.Intent
import android.graphics.Point
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Surface
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import com.cloudwebrtc.webrtc.utils.EglUtils
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.webrtc.MediaStream
import org.webrtc.SurfaceTextureHelper
import org.webrtc.VideoSource
import org.webrtc.VideoTrack
import java.util.UUID
import kotlin.math.min
import kotlin.math.roundToInt

internal class TogetherMedia(private val activity: FlutterFragmentActivity, engine: FlutterEngine) :
    DefaultLifecycleObserver, MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "nova/together/media")
    private val plugin = engine.plugins.get(FlutterWebRTCPlugin::class.java) as? FlutterWebRTCPlugin
    private val manager = activity.getSystemService(MediaProjectionManager::class.java)
    private val audio = TogetherAudio()
    private var adapter: AudioProcessingAdapter? = null
    private var capture: Projection? = null
    private var pending: MethodChannel.Result? = null
    private var grant: Intent? = null
    private val allowed: Boolean get() = activity.window.attributes.flags and
        WindowManager.LayoutParams.FLAG_SECURE == 0 && !activity.isFinishing
    private val picker = activity.activityResultRegistry.register(
        "nova.together.projection", ActivityResultContracts.StartActivityForResult()
    ) { response ->
        val result = pending ?: return@register
        pending = null
        grant = if (response.resultCode == Activity.RESULT_OK && allowed) response.data else null
        result.success(grant != null)
    }

    init {
        activity.lifecycle.addObserver(this)
        channel.setMethodCallHandler(this)
    }

    private fun bind(): Boolean {
        val next = plugin?.audioProcessingController?.capturePostProcessing ?: return false
        if (adapter !== next) {
            adapter?.removeProcessor(audio)
            next.addProcessor(audio)
            adapter = next
        }
        return true
    }

    private fun releaseAudio() {
        adapter?.removeProcessor(audio)
        adapter = null
        audio.isolate = false
        audio.gain = 1f
        audio.reset(48000)
    }

    override fun onDestroy(owner: LifecycleOwner) {
        channel.setMethodCallHandler(null)
        picker.unregister()
        pending?.success(false)
        pending = null
        grant = null
        capture?.stop()
        releaseAudio()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "capabilities" -> {
                    val usable = plugin?.audioProcessingController != null
                    result.success(mapOf("playback" to (usable && Build.VERSION.SDK_INT >= 29),
                        "sensitivity" to usable, "isolation" to usable))
                }
                "sensitivity" -> {
                    val value = (call.arguments as Double).coerceIn(0.0, 1.0)
                    audio.gain = (value * 2).toFloat()
                    result.success(bind())
                }
                "isolation" -> {
                    audio.isolate = call.arguments == true
                    result.success(bind())
                }
                "releaseAudio" -> {
                    releaseAudio()
                    result.success(null)
                }
                "request" -> {
                    if (pending != null || !allowed || capture != null || manager == null) {
                        result.success(false)
                        return
                    }
                    grant = null
                    pending = result
                    // The default picker offers app-only sharing where supported.
                    picker.launch(manager.createScreenCaptureIntent())
                }
                "start" -> {
                    val token = grant
                    grant = null
                    check(allowed && capture == null && token != null)
                    val id = checkNotNull(call.argument<String>("id"))
                    val stream = checkNotNull(plugin?.getStreamForId(id, ""))
                    val permission = checkNotNull(manager?.getMediaProjection(Activity.RESULT_OK, token))
                    val session = Projection(id, permission, stream,
                        checkNotNull(call.argument<Int>("height")), checkNotNull(call.argument<Int>("fps")))
                    capture = session
                    session.start(call.argument<Boolean>("audio") == true)
                    result.success(true)
                }
                "pause" -> {
                    val session = checkNotNull(capture)
                    check(session.id == call.argument<String>("id"))
                    val pause = call.argument<Boolean>("paused") == true
                    check(pause || allowed)
                    session.paused = pause
                    audio.paused = pause
                    result.success(true)
                }
                "stop" -> {
                    capture?.takeIf { it.id == call.arguments }?.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: RuntimeException) {
            if (call.method == "request") pending = null
            if (call.method == "start") capture?.stop()
            result.error("media_${call.method}", error.javaClass.simpleName, null)
        }
    }

    @Suppress("DEPRECATION")
    private inner class Projection(
        val id: String, val projection: MediaProjection, val stream: MediaStream,
        val height: Int, val fps: Int
    ) : MediaProjection.Callback(), DisplayManager.DisplayListener {
        private val displays = activity.getSystemService(DisplayManager::class.java)
        private val handler = Handler(Looper.getMainLooper())
        private var texture: SurfaceTextureHelper? = null
        private var source: VideoSource? = null
        private var surface: Surface? = null
        private var display: VirtualDisplay? = null
        private var track: VideoTrack? = null
        private var widthPx = 0
        private var heightPx = 0
        @Volatile var paused = false

        fun start(withAudio: Boolean) {
            projection.registerCallback(this, handler)
            val factory = checkNotNull(plugin?.peerConnectionFactory)
            val video = factory.createVideoSource(true)
            source = video
            val helper = checkNotNull(SurfaceTextureHelper.create("NovaProjection", EglUtils.getRootEglBaseContext()))
            texture = helper
            val initial = Point()
            activity.windowManager.defaultDisplay.getRealSize(initial)
            resize(initial.x, initial.y)
            val output = Surface(helper.surfaceTexture)
            surface = output
            display = checkNotNull(projection.createVirtualDisplay("Nova Together", widthPx, heightPx,
                activity.resources.displayMetrics.densityDpi, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                output, null, handler))
            if (Build.VERSION.SDK_INT < 34) displays?.registerDisplayListener(this, handler)
            if (withAudio) {
                check(Build.VERSION.SDK_INT >= 29 && bind())
                audio.start(projection)
            }
            val screen = factory.createVideoTrack(UUID.randomUUID().toString(), video)
            track = screen
            check(stream.addTrack(screen))
            val observer = video.capturerObserver
            observer.onCapturerStarted(true)
            helper.startListening { frame -> if (!paused) observer.onFrameCaptured(frame) }
        }

        private fun resize(width: Int, h: Int) {
            if (width <= 0 || h <= 0 || capture !== this) return
            val scale = min(1.0, min(height.toDouble() / min(width, h), height * 16.0 / (9 * maxOf(width, h))))
            val w = (width * scale / 2).roundToInt().coerceAtLeast(1) * 2
            val next = (h * scale / 2).roundToInt().coerceAtLeast(1) * 2
            if (w == widthPx && next == heightPx) return
            widthPx = w
            heightPx = next
            texture?.setTextureSize(w, next)
            texture?.surfaceTexture?.setDefaultBufferSize(w, next)
            source?.adaptOutputFormat(w, next, fps)
            display?.resize(w, next, activity.resources.displayMetrics.densityDpi)
        }

        override fun onCapturedContentResize(width: Int, height: Int) = resize(width, height)
        override fun onDisplayAdded(id: Int) = Unit
        override fun onDisplayRemoved(id: Int) = Unit
        override fun onDisplayChanged(id: Int) {
            val current = activity.windowManager.defaultDisplay
            if (id != current.displayId) return
            val size = Point()
            current.getRealSize(size)
            resize(size.x, size.y)
        }

        override fun onStop() {
            if (capture !== this) return
            paused = true
            audio.stop()
            channel.invokeMethod("ended", id)
        }

        fun stop() {
            if (capture !== this) return
            capture = null
            paused = true
            projection.unregisterCallback(this)
            displays?.unregisterDisplayListener(this)
            audio.stop()
            if (audio.gain == 1f && !audio.isolate) releaseAudio()
            texture?.stopListening()
            source?.capturerObserver?.onCapturerStopped()
            display?.release()
            surface?.release()
            projection.stop()
            texture?.dispose()
            track?.let {
                if (!it.isDisposed) {
                    if (stream.videoTracks.contains(it)) stream.removeTrack(it)
                    it.dispose()
                }
            }
            source?.dispose()
        }
    }
}
