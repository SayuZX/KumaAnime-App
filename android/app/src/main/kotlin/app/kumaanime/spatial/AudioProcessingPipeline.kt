package app.kumaanime.spatial

import android.content.Context
import android.media.AudioRouting
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.StreamMetadata
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.RenderersFactory
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.MediaCodecAudioRenderer
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import com.jhomlala.better_player.PlayerAudioPipeline
import java.nio.ByteBuffer

internal object SpatialAudioProcessor {
    val available = try {
        System.loadLibrary("nova_spatial")
        val probe = create(48000, 2)
        if (probe != 0L) destroy(probe)
        probe != 0L
    } catch (_: LinkageError) { false } catch (_: SecurityException) { false }

    external fun create(rate: Int, channels: Int): Long
    external fun configure(handle: Long, values: FloatArray)
    external fun flush(handle: Long)
    external fun destroy(handle: Long)
    external fun process(handle: Long, output: ByteBuffer, size: Int): Int
}

/** Media3 owns queueInput/flush/reset on its playback thread. Parameter design
 * and lifetime changes serialize with each other, never with queueInput. */
private class SpatialPcm : BaseAudioProcessor() {
    private var handle = 0L
    private var values = FloatArray(8)
    @Volatile var allowed = false
    @Volatile var failed = false
    @Volatile var format: AudioFormat = AudioFormat.NOT_SET
    @Volatile var wetAt = 0L
    @Volatile var active = false
    @Volatile private var revision = 0
    @Volatile var wetRevision = -1
    val processing get() = wetRevision == revision && wetAt > 0 &&
        SystemClock.elapsedRealtime() - wetAt < 750 && !failed && allowed && values[0] > 0

    @Synchronized fun update(next: FloatArray) {
        if (next.contentEquals(values)) return
        values = next
        if (handle != 0L) SpatialAudioProcessor.configure(handle, next)
        revision++
    }

    override fun onConfigure(input: AudioFormat): AudioFormat =
        if (allowed && SpatialAudioProcessor.available && input.channelCount == 2 &&
            input.sampleRate in 32000..96000 && input.encoding == C.ENCODING_PCM_16BIT) input
        else AudioFormat.NOT_SET

    @Synchronized override fun onFlush(streamMetadata: StreamMetadata) {
        val input = inputAudioFormat
        if (handle != 0L && (format != input || !isActive)) releaseHandle()
        format = input
        wetAt = 0
        active = isActive
        if (!active) return
        if (handle == 0L) {
            handle = SpatialAudioProcessor.create(input.sampleRate, input.channelCount)
            if (handle == 0L) failed = true
            else SpatialAudioProcessor.configure(handle, values)
        }
        if (handle != 0L) SpatialAudioProcessor.flush(handle)
        // Reserve at format negotiation, including after reset, not on queueInput.
        replaceOutputBuffer(BLOCK_BYTES).flip()
    }

    override fun queueInput(input: ByteBuffer) {
        val size = minOf(input.remaining(), BLOCK_BYTES)
        val end = input.limit()
        val output = replaceOutputBuffer(size)
        input.limit(input.position() + size)
        output.put(input).flip()
        input.limit(end)
        if (failed || !allowed || handle == 0L || size == 0) return
        val generation = revision
        when (SpatialAudioProcessor.process(handle, output, size)) {
            1 -> {
                wetAt = SystemClock.elapsedRealtime()
                wetRevision = generation
            }
            0 -> wetAt = 0
            else -> failed = true
        }
    }

    private fun releaseHandle() {
        if (handle != 0L) SpatialAudioProcessor.destroy(handle)
        handle = 0L
    }

    @Synchronized override fun onReset() {
        releaseHandle()
        active = false
        wetAt = 0
        format = AudioFormat.NOT_SET
    }

    private companion object { const val BLOCK_BYTES = 16384 }
}

internal class AudioProcessingPipeline(
    context: Context, private val changed: () -> Unit,
    private val onClose: (AudioProcessingPipeline) -> Unit
) : PlayerAudioPipeline(context), AnalyticsListener, Player.Listener {
    private val pcm = SpatialPcm()
    private val main = Handler(Looper.getMainLooper())
    private val routeChanged = AudioRouting.OnRoutingChangedListener { if (it === track) changed() }
    private var player: ExoPlayer? = null
    @Volatile var track: AudioTrack? = null
        private set
    var underruns = 0
        private set
    private var firstUnderrun = 0L
    private var burst = 0
    val playing get() = player?.isPlaying == true
    val processing get() = playing && pcm.processing
    val local get() = pcm.allowed
    val failed get() = pcm.failed
    val channels get() = pcm.format.channelCount.coerceAtLeast(0)
    val rate get() = pcm.format.sampleRate.coerceAtLeast(0)
    val supported get() = local && pcm.active
    val session get() = player?.audioSessionId ?: 0

    fun audioOnly(context: Context) = RenderersFactory { handler, _, events, _, _ ->
        arrayOf(MediaCodecAudioRenderer(context, MediaCodecSelector.DEFAULT, true,
            handler, events, buildAudioSink(context, false, false)))
    }

    override fun bind(player: ExoPlayer) {
        this.player = player
        player.addAnalyticsListener(this)
        player.addListener(this)
    }

    override fun source(localProgressive: Boolean) {
        pcm.allowed = localProgressive
        pcm.wetAt = 0
        pcm.failed = false
        underruns = 0
        burst = 0
    }

    fun update(values: FloatArray) = pcm.update(values)
    override fun onIsPlayingChanged(isPlaying: Boolean) = changed()
    override fun onAudioSessionIdChanged(audioSessionId: Int) = changed()

    override fun onAudioUnderrun(eventTime: AnalyticsListener.EventTime, bufferSize: Int,
                                 bufferSizeMs: Long, elapsedSinceLastFeedMs: Long) {
        underruns++
        if (!pcm.processing) return
        val now = SystemClock.elapsedRealtime()
        if (burst == 0 || now - firstUnderrun > 5000) {
            firstUnderrun = now
            burst = 0
        }
        if (++burst >= 3) {
            pcm.failed = true
            changed()
        }
    }

    @Suppress("DEPRECATION")
    override fun buildAudioSink(context: Context, enableFloatOutput: Boolean,
                                enableAudioOutputPlaybackParams: Boolean): AudioSink =
        DefaultAudioSink.Builder(context)
            .setEnableFloatOutput(enableFloatOutput)
            .setEnableAudioOutputPlaybackParameters(enableAudioOutputPlaybackParams)
            .setAudioProcessors(arrayOf(pcm))
            .setAudioTrackProvider { config, attrs, sessionId, app ->
                DefaultAudioSink.AudioTrackProvider.DEFAULT.getAudioTrack(config, attrs, sessionId, app)
                    .also { next ->
                        main.post {
                            if (player == null) return@post
                            track?.removeOnRoutingChangedListener(routeChanged)
                            track = next
                            next.addOnRoutingChangedListener(routeChanged, main)
                            changed()
                        }
                    }
            }.build()

    override fun close() {
        // DefaultAudioSink.reset owns destruction, including asynchronous player teardown.
        player = null
        track?.removeOnRoutingChangedListener(routeChanged)
        track = null
        main.removeCallbacksAndMessages(null)
        onClose(this)
    }
}
