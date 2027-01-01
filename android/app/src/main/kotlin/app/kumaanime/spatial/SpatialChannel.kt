package app.kumaanime.spatial

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.FileDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import com.jhomlala.better_player.PlayerAudioPipeline
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class SpatialChannel(private val context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private var lifecycle: Lifecycle? = null
    private var musicPipeline: AudioProcessingPipeline? = null
    private val channel = MethodChannel(messenger, "app.kumaanime/spatial")
    private val pipelines = mutableSetOf<AudioProcessingPipeline>()
    private val main = Handler(Looper.getMainLooper())
    private var settings = FloatArray(8)
    private var preview: ExoPlayer? = null
    private var previewPipeline: AudioProcessingPipeline? = null
    private var source = "none"
    private var request = 0L
    private var disposed = false
    private val devices = AudioDeviceManager(context, ::changed)
    private val factory: (Context) -> PlayerAudioPipeline = { newPipeline(it) }
    private val visibility = LifecycleEventObserver { _, event ->
        if (event == Lifecycle.Event.ON_PAUSE) finish(false)
    }

    init {
        PlayerAudioPipeline.create = factory
        channel.setMethodCallHandler(this)
    }

    fun attach(next: Lifecycle?) {
        lifecycle?.removeObserver(visibility)
        if (lifecycle !== next) finish(false)
        lifecycle = next
        next?.addObserver(visibility)
    }

    fun musicPipeline(): AudioProcessingPipeline {
        check(musicPipeline == null)
        return newPipeline(context).also {
            musicPipeline = it
            it.source(true)
        }
    }

    private fun newPipeline(app: Context): AudioProcessingPipeline {
        val pipeline = AudioProcessingPipeline(app, ::changed) {
            pipelines.remove(it)
            if (musicPipeline === it) musicPipeline = null
            changed()
        }
        pipelines.add(pipeline)
        pipeline.update(settings)
        return pipeline
    }

    private fun changed() {
        if (!disposed) channel.invokeMethod("changed", null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "configure" -> {
                val args = call.arguments as? List<*>
                if (args == null || args.size != 8 || args.any { it !is Number || !it.toDouble().isFinite() }) {
                    return result.error("settings", "Invalid spatial parameters", null)
                }
                settings = FloatArray(8) { (args[it] as Number).toFloat() }
                for (pipeline in pipelines) pipeline.update(settings)
            }
            "status" -> return result.success(snapshot())
            "stop" -> stop()
            "play" -> {
                val path = call.argument<String>("path")
                val type = call.argument<String>("source")
                val id = call.argument<Number>("id")
                if (path == null || !File(path).isAbsolute || id == null || (type != "localAudio" && type != "demo")) {
                    return result.error("source", "Local files only", null)
                }
                if (lifecycle?.currentState?.isAtLeast(Lifecycle.State.RESUMED) != true || !devices.playbackAllowed()) {
                    return result.error("focus", "Audio session is busy", null)
                }
                try {
                    play(File(path), type, id.toLong())
                } catch (_: RuntimeException) {
                    stop()
                    return result.error("playback", "Cannot start audio preview", null)
                }
            }
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun snapshot(): Map<String, Any> {
        val pipeline = previewPipeline ?: pipelines.lastOrNull { it.playing } ?: pipelines.lastOrNull()
        val output = devices.output(pipeline?.track)
        val name = output?.productName?.toString().orEmpty()
        val type = when {
            previewPipeline != null -> source
            pipeline == null -> "none"
            pipeline === musicPipeline -> "localAudio"
            pipeline.local -> "localVideo"
            else -> "unsupported"
        }
        return mapOf(
            "available" to SpatialAudioProcessor.available, "device" to name,
            "loadFailed" to !SpatialAudioProcessor.available,
            "deviceKey" to (output?.let { "${it.type}:$name" } ?: "default"),
            "route" to devices.route(output), "systemSpatial" to devices.systemSpatial(),
            "source" to type, "playing" to (pipeline?.playing == true),
            "processing" to (pipeline?.processing == true),
            "failed" to (pipeline?.failed == true),
            "unsupported" to (pipeline != null && (!pipeline.local ||
                (pipeline.playing && !pipeline.supported && SpatialAudioProcessor.available))),
            "rate" to (pipeline?.rate ?: 0), "channels" to (pipeline?.channels ?: 0),
            "session" to (pipelines.lastOrNull { it !== previewPipeline && it !== musicPipeline }?.session ?: 0),
            "underruns" to (pipeline?.underruns ?: 0)
        )
    }

    private fun play(file: File, type: String, id: Long) {
        stop()
        request = id
        source = type
        val pipeline = newPipeline(context)
        previewPipeline = pipeline
        pipeline.source(true)
        val player = ExoPlayer.Builder(context, pipeline).build()
        preview = player
        pipeline.bind(player)
        player.setAudioAttributes(AudioAttributes.DEFAULT, true)
        player.setHandleAudioBecomingNoisy(true)
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true).build()
        player.addListener(object : Player.Listener {
            fun end(error: Boolean) {
                main.post { if (preview === player) finish(error) }
            }
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) end(false)
            }
            override fun onPlayWhenReadyChanged(ready: Boolean, reason: Int) {
                if (!ready) end(false)
            }
            override fun onPlaybackSuppressionReasonChanged(reason: Int) {
                if (reason != Player.PLAYBACK_SUPPRESSION_REASON_NONE) end(false)
            }
            override fun onPlayerError(error: PlaybackException) = end(true)
        })
        // FileDataSource + progressive extractor cannot follow a playlist onto the network.
        player.setMediaSource(ProgressiveMediaSource.Factory(FileDataSource.Factory())
            .createMediaSource(MediaItem.fromUri(Uri.fromFile(file))))
        player.prepare()
        player.play()
    }

    private fun finish(error: Boolean) {
        if (preview == null) return
        stop()
        if (!disposed) channel.invokeMethod("ended", mapOf("id" to request, "error" to error))
    }

    private fun stop() {
        val player = preview
        preview = null
        player?.release()
        previewPipeline?.close()
        previewPipeline = null
        source = "none"
    }

    fun dispose() {
        disposed = true
        if (PlayerAudioPipeline.create === factory) PlayerAudioPipeline.create = null
        channel.setMethodCallHandler(null)
        attach(null)
        devices.close()
        stop()
        main.removeCallbacksAndMessages(null)
        pipelines.clear()
    }
}
