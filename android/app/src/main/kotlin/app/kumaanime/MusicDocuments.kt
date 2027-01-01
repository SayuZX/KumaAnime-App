package app.kumaanime

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.provider.OpenableColumns
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Executors

/** The activity is needed only to launch and receive the system document picker. */
internal class MusicDocuments(private val context: Context, private val main: Handler) :
    PluginRegistry.ActivityResultListener {
    private val worker = Executors.newSingleThreadExecutor()
    private val resolver = context.contentResolver
    private val covers = File(context.cacheDir, "nova_music_art")
    private var binding: ActivityPluginBinding? = null
    private var pending: MethodChannel.Result? = null
    private var importing = false
    @Volatile private var disposed = false

    fun attach(next: ActivityPluginBinding?, rotating: Boolean = false) {
        binding?.removeActivityResultListener(this)
        binding = next
        next?.addActivityResultListener(this)
        if (next == null && !rotating && !importing) cancel()
    }

    fun pick(result: MethodChannel.Result) {
        val activity = binding?.activity
        if (pending != null || activity == null || activity.isFinishing || activity.isDestroyed) {
            return result.error("music_picker", "Cannot open audio picker", null)
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = "audio/*"
            addCategory(Intent.CATEGORY_OPENABLE)
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "application/ogg"))
            addFlags(READ or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        pending = result
        try {
            activity.startActivityForResult(intent, REQUEST)
        } catch (_: ActivityNotFoundException) {
            unavailable()
        } catch (_: SecurityException) {
            unavailable()
        }
    }

    private fun unavailable() {
        pending?.error("music_picker", "Audio picker unavailable", null)
        pending = null
    }

    private fun cancel() {
        pending?.success(emptyList<Any>())
        pending = null
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST || pending == null || importing) return false
        if (resultCode != Activity.RESULT_OK || data == null) {
            cancel()
            return true
        }
        val grant = READ or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
        if (data.flags and grant != grant) {
            unavailable()
            return true
        }
        importing = true
        worker.execute {
            val uris = linkedSetOf<Uri>()
            data.data?.let(uris::add)
            data.clipData?.let { clip ->
                for (index in 0 until clip.itemCount) clip.getItemAt(index).uri?.let(uris::add)
            }
            val tracks = mutableListOf<MutableMap<String, Any>>()
            val cache = covers.listFiles()?.sortedBy { it.lastModified() }?.toCollection(linkedSetOf())
                ?: linkedSetOf()
            for (uri in uris) {
                if (disposed) break
                if (!isDocumentUri(uri)) continue
                provider { importAudio(uri, cache) }?.let(tracks::add)
            }
            if (tracks.size > MAX_COVERS) {
                for (track in tracks) {
                    val art = track["art"] as? String ?: continue
                    if (File(requireNotNull(Uri.parse(art).path)) !in cache) track.remove("art")
                }
            }
            main.post {
                importing = false
                if (tracks.isEmpty()) unavailable() else pending?.success(tracks)
                pending = null
            }
        }
        return true
    }

    private fun importAudio(uri: Uri, cache: MutableSet<File>): MutableMap<String, Any>? {
        if (!isAudioDocument(resolver.getType(uri))) return null
        val media = MediaMetadataRetriever()
        try {
            media.setDataSource(context, uri)
            fun tag(key: Int) = media.extractMetadata(key)?.trim()?.takeIf { it.isNotEmpty() }?.take(512)
            if (tag(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) != "yes" ||
                tag(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) == "yes") return null
            val title = tag(MediaMetadataRetriever.METADATA_KEY_TITLE) ?: provider {
                resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0)?.substringBeforeLast('.')?.trim()?.take(512) else null
                }
            }?.takeIf { it.isNotEmpty() } ?: return null
            val artist = tag(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                ?: tag(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST)
            val album = tag(MediaMetadataRetriever.METADATA_KEY_ALBUM)
            val duration = tag(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
            resolver.takePersistableUriPermission(uri, READ)
            if (resolver.persistedUriPermissions.none { it.isReadPermission && it.uri == uri }) return null
            val track = mutableMapOf<String, Any>("uri" to uri.toString(), "title" to title)
            if (artist != null) track["artist"] = artist
            if (album != null) track["album"] = album
            if (duration != null && duration > 0) track["seconds"] = duration / 1000
            // MediaMetadataRetriever has no bounded read API for an embedded picture.
            val artwork = try {
                provider { media.embeddedPicture?.let { saveCover(uri, it, cache) } }
            } catch (_: OutOfMemoryError) {
                null
            }
            if (artwork != null) track["art"] = artwork
            return track
        } finally {
            provider { media.release() }
        }
    }

    /** Bad metadata, a revoked grant or a dead cloud provider must not discard the rest of a batch. */
    private inline fun <T> provider(block: () -> T): T? = try {
        block()
    } catch (_: IOException) {
        null
    } catch (_: RuntimeException) {
        null
    }

    private fun coverFile(uri: Uri): File {
        val id = MessageDigest.getInstance("SHA-256").digest(uri.toString().toByteArray())
            .joinToString("") { "%02x".format(it) }
        return File(covers, "$id.jpg")
    }

    private fun saveCover(uri: Uri, data: ByteArray, cache: MutableSet<File>): String? {
        if (data.size !in 1..8 * 1024 * 1024) return null
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, options)
        val side = maxOf(options.outWidth, options.outHeight)
        if (side !in 1..32768) return null
        options.inSampleSize = 1
        while (side > 1024 * options.inSampleSize) options.inSampleSize *= 2
        options.inJustDecodeBounds = false
        val bitmap = BitmapFactory.decodeByteArray(data, 0, data.size, options) ?: return null
        val temp = File(covers, "cover.tmp")
        try {
            if (!covers.isDirectory && !covers.mkdirs()) return null
            fun encode(image: Bitmap) = temp.outputStream().buffered().use {
                image.compress(Bitmap.CompressFormat.JPEG, 86, it)
            } && temp.length() in 1L..MAX_ART_BYTES
            if (!encode(bitmap)) {
                val small = Bitmap.createScaledBitmap(bitmap, maxOf(1, bitmap.width / 2), maxOf(1, bitmap.height / 2), true)
                try {
                    if (!encode(small)) return null
                } finally {
                    small.recycle()
                }
            }
            val file = coverFile(uri)
            cache.remove(file)
            while (cache.size >= MAX_COVERS) {
                val oldest = cache.first()
                if (!oldest.delete() && oldest.exists()) return null
                cache.remove(oldest)
            }
            if (!temp.renameTo(file)) return null
            cache.add(file)
            return Uri.fromFile(file).toString()
        } finally {
            bitmap.recycle()
            temp.delete()
        }
    }

    fun release(value: String?, result: MethodChannel.Result) {
        val uri = value?.let(Uri::parse)
        if (uri == null || !isDocumentUri(uri)) {
            return result.error("music_invalid", "Invalid document", null)
        }
        worker.execute {
            val released = provider {
                if (resolver.persistedUriPermissions.any { it.isReadPermission && it.uri == uri }) {
                    resolver.releasePersistableUriPermission(uri, READ)
                }
                coverFile(uri).delete()
                true
            }
            main.post {
                if (!disposed) {
                    if (released == true) result.success(null)
                    else result.error("music_permission", "Could not release audio document", null)
                }
            }
        }
    }

    fun dispose() {
        disposed = true
        attach(null)
        cancel()
        worker.shutdownNow()
    }

    private companion object {
        const val REQUEST = 0x4e4d
        const val READ = Intent.FLAG_GRANT_READ_URI_PERMISSION
        const val MAX_ART_BYTES = 256L * 1024
        const val MAX_COVERS = 64
    }
}
