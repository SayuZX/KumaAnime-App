package app.kumaanime

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.roundToInt

// video_compress's TrimDataSource can keep the previous keyframe and the
// intervening frames. Do not expose those samples in an edited attachment.
internal class NChatVideoExport(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "nova/nchat/video_export")
    private var active: Job? = null
    private val frames = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "inspect", "frame" -> frames.execute {
                    val data = try {
                        read(call)
                    } catch (_: Exception) {
                        null
                    } catch (_: OutOfMemoryError) {
                        // Pre-27 devices have no downsampled frame API.
                        null
                    }
                    main.post { result.success(data) }
                }
                "cancel" -> {
                    if (call.arguments == active?.output?.path) active?.cancel()
                    result.success(null)
                }
                "export" -> try {
                    check(active == null)
                    val source = File(requireNotNull(call.argument<String>("source")))
                    val output = File(requireNotNull(call.argument<String>("output")))
                    require(source.isFile && !output.exists() && output.name == "video.mp4")
                    require(output.canonicalPath.startsWith(context.dataDir.canonicalPath + File.separator))
                    val job = Job(output, result)
                    active = job
                    try {
                        job.start(source, call)
                    } catch (e: RuntimeException) {
                        job.finish(false)
                    }
                } catch (e: Exception) {
                    result.error("video_export_unavailable", null, null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun read(call: MethodCall): Any? {
        val source = call.argument<String>("source") ?: return null
        val media = MediaMetadataRetriever()
        try {
            media.setDataSource(source)
            val width = media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: return null
            val height = media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: return null
            if (width <= 0 || height <= 0) return null
            if (call.method == "inspect") {
                val rotation = media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()
                val swap = rotation == 90 || rotation == 270
                return mapOf(
                    "width" to if (swap) height else width,
                    "height" to if (swap) width else height,
                    "durationMs" to media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull(),
                    "audio" to (media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"),
                )
            }
            val time = call.argument<Number>("positionMicros")?.toLong()?.coerceAtLeast(0) ?: 0L
            val mode = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            val bitmap = if (Build.VERSION.SDK_INT >= 27) {
                media.getScaledFrameAtTime(time, mode, 512, 512)
            } else {
                media.getFrameAtTime(time, mode)
            } ?: return null
            try {
                val scale = 512.0 / maxOf(bitmap.width, bitmap.height)
                val frame = if (scale >= 1) bitmap else Bitmap.createScaledBitmap(bitmap,
                    (bitmap.width * scale).roundToInt().coerceAtLeast(1),
                    (bitmap.height * scale).roundToInt().coerceAtLeast(1), true)
                try {
                    val stream = ByteArrayOutputStream()
                    return if (frame.compress(Bitmap.CompressFormat.JPEG, 85, stream)) stream.toByteArray() else null
                } finally {
                    if (frame !== bitmap) frame.recycle()
                }
            } finally {
                bitmap.recycle()
            }
        } finally {
            media.release()
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        frames.shutdown()
        active?.cancel()
    }

    private inner class Job(val output: File, private val result: MethodChannel.Result) : Transformer.Listener {
        private var transformer: Transformer? = null
        private var muted = false

        fun start(source: File, call: MethodCall) {
            muted = call.argument<Boolean>("muted") == true || call.argument<Boolean>("audio") == false
            val clip = MediaItem.ClippingConfiguration.Builder()
            call.argument<Number>("startMs")?.let { clip.setStartPositionMs(it.toLong()) }
            call.argument<Number>("endMs")?.let { clip.setEndPositionMs(it.toLong()) }
            val item = MediaItem.Builder()
                .setUri(Uri.fromFile(source))
                .setClippingConfiguration(clip.build())
                .build()
            val edit = EditedMediaItem.Builder(item).setRemoveAudio(muted)
            call.argument<Int>("height")?.let { height ->
                edit.setEffects(Effects(emptyList(), listOf(Presentation.createForHeight(height))))
            }
            val items = listOf(edit.build())
            val sequence = if (muted) EditedMediaItemSequence.withVideoFrom(items)
                else EditedMediaItemSequence.withAudioAndVideoFrom(items)
            val composition = Composition.Builder(sequence)
                .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
                .build()
            // Transformer remuxes already compatible tracks, including AVC
            // and AAC, when no decode/scale is necessary.
            val encoder = Transformer.Builder(context)
                .setUsePlatformDiagnostics(false)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(this)
                .build()
            transformer = encoder
            encoder.start(composition, output.path)
        }

        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
            val audio = exportResult.audioMimeType
            finish(exportResult.videoMimeType == MimeTypes.VIDEO_H264 && exportResult.videoFrameCount > 0 &&
                (if (muted) audio == null else audio == MimeTypes.AUDIO_AAC))
        }

        override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
            finish(false)
        }

        fun cancel() {
            try {
                transformer?.cancel()
            } catch (_: IllegalStateException) {
                // A codec failure and a lifecycle cancellation can arrive together.
            } finally {
                finish(false)
            }
        }

        fun finish(success: Boolean) {
            if (active !== this) return
            active = null
            if (!success) output.delete()
            result.success(success)
        }
    }
}
