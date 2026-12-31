package app.kumaanime

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/** Only the foreground reader may consume the user's hardware volume keys. */
class NovaReaderBridge(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "kumaanime.app/reader")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var navigation = false
    private var closed = false
    private var decoder: BitmapRegionDecoder? = null
    private var currentFile: String? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "heapMb" -> result.success((Runtime.getRuntime().maxMemory() shr 20).toInt())
                "volume" -> {
                    navigation = call.arguments == true
                    result.success(null)
                }
                "release" -> {
                    worker.execute { release() }
                    result.success(null)
                }
                "tile" -> worker.execute {
                    try {
                        val pixels = decode(call)
                        main.post { if (!closed) result.success(pixels) }
                    } catch (_: Exception) {
                        release()
                        main.post { if (!closed) result.error("image", null, null) }
                    } catch (_: OutOfMemoryError) {
                        release()
                        main.post { if (!closed) result.error("memory", null, null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispatch(event: KeyEvent): Boolean {
        if (!navigation) return false
        val step = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> -1
            KeyEvent.KEYCODE_VOLUME_DOWN -> 1
            else -> return false
        }
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            channel.invokeMethod("step", step)
        }
        return true
    }

    @Suppress("DEPRECATION")
    private fun decode(call: MethodCall): Map<String, Any> {
        val file = requireNotNull(call.argument<String>("file"))
        fun int(key: String) = requireNotNull(call.argument<Int>(key))
        val area = Rect(int("left"), int("top"), int("right"), int("bottom"))
        val target = int("width").coerceIn(1, 3072)
        if (file != currentFile) {
            release()
            decoder = BitmapRegionDecoder.newInstance(file, false)
            currentFile = file
        }
        val source = requireNotNull(decoder)
        require(!area.isEmpty && area.left >= 0 && area.top >= 0 &&
            area.right <= source.width && area.bottom <= source.height)
        // Decode only the requested strip. inSampleSize is rounded down to a power
        // of two by the platform; account for that before budgeting native pixels.
        var sample = 1
        val pixels = area.width().toLong() * area.height()
        val limit = int("pixels").coerceIn(131072, 2097152)
        while (area.width() / (sample * 2) >= target || pixels / sample / sample > limit) {
            sample *= 2
        }
        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inSampleSize = sample
        }
        val tile = requireNotNull(source.decodeRegion(area, options))
        try {
            require(tile.config == Bitmap.Config.ARGB_8888)
            val data = ByteArray(tile.byteCount)
            tile.copyPixelsToBuffer(ByteBuffer.wrap(data))
            return mapOf("width" to tile.width, "height" to tile.height,
                "stride" to tile.rowBytes, "rgba" to data)
        } finally {
            tile.recycle()
        }
    }

    private fun release() {
        decoder?.recycle()
        decoder = null
        currentFile = null
    }

    fun dispose() {
        closed = true
        navigation = false
        channel.setMethodCallHandler(null)
        worker.execute { release() }
        worker.shutdown()
    }
}
