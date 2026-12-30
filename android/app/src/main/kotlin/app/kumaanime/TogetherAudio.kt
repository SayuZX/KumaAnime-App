package app.kumaanime

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Process
import androidx.annotation.RequiresApi
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max

/** The WebRTC capture hook operates on the first (mono) channel, in 10 ms
 * FloatS16 frames after AEC/NS. Never wait for playback data on this thread. */
internal class TogetherAudio : AudioProcessingAdapter.ExternalAudioFrameProcessing {
    @Volatile var gain = 1f
    @Volatile var isolate = false
    @Volatile var paused = false
    private var floor = 80f
    private var hold = 0
    private var gate = 1f
    private val playback = ShortArray(480)
    private var recorder: AudioRecord? = null

    override fun initialize(sampleRateHz: Int, numChannels: Int) = reset(sampleRateHz)

    override fun reset(newRate: Int) {
        floor = 80f
        gate = 1f
        hold = 0
    }

    @RequiresApi(29)
    @SuppressLint("MissingPermission")
    fun start(projection: MediaProjection) {
        val capture = AudioPlaybackCaptureConfiguration.Builder(projection)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .excludeUid(Process.myUid())
            .build()
        val format = AudioFormat.Builder().setChannelMask(AudioFormat.CHANNEL_IN_MONO)
            .setSampleRate(48000).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build()
        val minimum = AudioRecord.getMinBufferSize(48000, format.channelMask, format.encoding)
        check(minimum > 0)
        val audio = AudioRecord.Builder().setAudioPlaybackCaptureConfig(capture)
            .setAudioFormat(format).setBufferSizeInBytes(max(3840, minimum)).build()
        try {
            audio.startRecording()
            check(audio.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            synchronized(this) {
                paused = false
                recorder = audio
            }
        } catch (error: RuntimeException) {
            audio.release()
            throw error
        }
    }

    fun stop() {
        val audio = synchronized(this) { recorder.also { recorder = null } } ?: return
        audio.release()
    }

    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        if (numFrames <= 0 || numFrames > buffer.capacity() / 4) return
        val samples = synchronized(this) {
            recorder?.read(playback, 0, playback.size, AudioRecord.READ_NON_BLOCKING) ?: 0
        }
        val mix = samples > 0 && !paused
        val level = gain
        val isolation = isolate
        if (level == 1f && !isolation && !mix && gate == 1f) return
        buffer.order(ByteOrder.nativeOrder())
        var target = 1f
        if (isolation) {
            var energy = 0f
            for (index in 0 until numFrames) {
                val sample = buffer.getFloat(index * 4)
                energy += sample * sample
            }
            val rms = kotlin.math.sqrt(energy / numFrames)
            // An adaptive expander after WebRTC's noise suppressor. Hold
            // across consonants, then fade the residual room noise away.
            floor += (rms - floor) * (if (rms < floor) .12f else .002f)
            floor = floor.coerceIn(25f, 400f)
            if (rms > floor * 2.4f) hold = 18 else if (hold > 0) hold--
            if (hold == 0) target = .05f
        }
        val step = (target - gate) / numFrames
        for (index in 0 until numFrames) {
            val offset = index * 4
            val mic = buffer.getFloat(offset) * level * (gate + index * step)
            val p = index * playback.size / numFrames
            val media = if (mix && p < samples) playback[p] * .6f else 0f
            buffer.putFloat(offset, (mic + media).coerceIn(-32768f, 32767f))
        }
        gate = target
    }
}
