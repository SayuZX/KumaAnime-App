package app.kumaanime

import android.content.Context
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.ContentDataSource
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpUtil
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import java.io.IOException
import java.io.InputStream
import java.io.InterruptedIOException
import java.net.URI
import java.net.URISyntaxException
import javax.net.ssl.HttpsURLConnection

private val extensions = setOf("mp3", "m4a", "flac", "wav", "ogg", "oga", "opus", "aac", "webm")
private val domain = Regex("(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}")
private val excludedHosts = setOf("youtube.com", "youtube-nocookie.com", "youtu.be", "googlevideo.com",
    "youtube.googleapis.com", "youtubei.googleapis.com", "ytimg.com")

internal fun directAudioUri(value: String, redirect: Boolean = false): URI? {
    if (value.length > 4096) return null
    val uri = try { URI(value) } catch (_: URISyntaxException) { return null }
    val host = uri.host?.lowercase() ?: return null
    if (!domain.matches(host) || uri.scheme != "https" || uri.rawUserInfo != null ||
        (!redirect && uri.rawQuery != null) || uri.rawFragment != null ||
        (uri.port != -1 && uri.port != 443) || uri.rawAuthority.endsWith(':') ||
        excludedHosts.any { host == it || host.endsWith(".$it") } ||
        uri.rawPath.substringAfterLast('.', "").lowercase() !in extensions) return null
    return uri
}

internal fun musicHttpError(code: Int): String = when (code) {
    401, 403, 404, 410 -> "expired"
    408, 429, in 500..599 -> "network"
    else -> "unsupported"
}

internal fun musicPlaybackError(error: PlaybackException): String {
    val source = generateSequence<Throwable>(error) { it.cause }.filterIsInstance<SourceFailure>().firstOrNull()
    return source?.reason ?: when (error.errorCode) {
        PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND, PlaybackException.ERROR_CODE_IO_NO_PERMISSION -> "permission"
        PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
        PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED -> "network"
        PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
        PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
        PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
        PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES,
        PlaybackException.ERROR_CODE_DECODING_FAILED -> "unsupported"
        else -> "unavailable"
    }
}

// Media3 logs playback exceptions. Never pass source URLs, provider messages or redirect targets to it.
private class SourceFailure(val reason: String) : IOException(reason)

private object NoRetries : DefaultLoadErrorHandlingPolicy(0) {
    override fun getRetryDelayMsFor(loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo) = C.TIME_UNSET
}

internal fun musicSource(context: Context, value: String): ProgressiveMediaSource? {
    if (value.length > 4096) return null
    val uri = Uri.parse(value)
    val factory = if (isDocumentUri(uri)) {
        DataSource.Factory { MusicDocument(context, uri) }
    } else {
        val url = directAudioUri(value) ?: return null
        DataSource.Factory { MusicStream(url) }
    }
    return ProgressiveMediaSource.Factory(factory).setLoadErrorHandlingPolicy(NoRetries)
        .createMediaSource(MediaItem.fromUri("nova-music:/audio"))
}

private class MusicDocument(
    private val context: Context, private val document: Uri,
    private val input: ContentDataSource = ContentDataSource(context)
) : DataSource by input {
    override fun open(dataSpec: DataSpec): Long = readDocument {
        val resolver = context.contentResolver
        if (resolver.persistedUriPermissions.none { it.isReadPermission && it.uri == document }) {
            throw SourceFailure("permission")
        }
        if (!isAudioDocument(resolver.getType(document))) throw SourceFailure("unsupported")
        input.open(dataSpec.withUri(document))
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int) = readDocument { input.read(buffer, offset, length) }
    override fun close() = readDocument { input.close() }
    override fun getUri(): Uri = Uri.EMPTY

    private inline fun <T> readDocument(block: () -> T): T = try {
        block()
    } catch (failure: SourceFailure) {
        throw failure
    } catch (_: SecurityException) {
        throw SourceFailure("permission")
    } catch (_: IOException) {
        throw SourceFailure("permission")
    } catch (_: IllegalArgumentException) {
        throw SourceFailure("unsupported")
    }
}

internal fun isDocumentUri(uri: Uri) = uri.scheme == "content" && !uri.authority.isNullOrEmpty() &&
    !uri.path.isNullOrEmpty() && uri.userInfo == null && uri.fragment == null && uri.port == -1 &&
    uri.toString().length <= 4096

internal fun isAudioDocument(mime: String?): Boolean {
    val type = mime?.substringBefore(';')?.trim()?.lowercase() ?: return false
    return type == "application/ogg" || (type.startsWith("audio/") && type.length > 6 &&
        !type.contains("mpegurl") && type != "audio/x-scpls" && type != "audio/*")
}

/** Direct files only. Validate each redirect before opening it, including seeks and reopens. */
private class MusicStream(private val address: URI) : BaseDataSource(true) {
    private var connection: HttpsURLConnection? = null
    private var stream: InputStream? = null
    private var remaining = C.LENGTH_UNSET.toLong()
    private var opened = false

    override fun getUri(): Uri = Uri.EMPTY

    override fun open(dataSpec: DataSpec): Long = network {
        transferInitializing(dataSpec)
        val response = connect(dataSpec)
        val range = response.getHeaderField("Content-Range")
        val size = response.getHeaderField("Content-Length")?.toLongOrNull()
        val code = response.responseCode
        if (code == 416 && range != null && HttpUtil.getDocumentSize(range) == dataSpec.position) {
            remaining = 0
        } else {
            if (code != 200 && code != 206) throw SourceFailure(musicHttpError(code))
            if (!isAudioDocument(response.contentType)) throw SourceFailure("unsupported")
            if (code == 206 && range?.startsWith("bytes ${dataSpec.position}-") != true) {
                throw SourceFailure("unsupported")
            }
            val skip = if (code == 200) dataSpec.position else 0L
            if (size != null && size < skip) throw SourceFailure("unsupported")
            remaining = if (dataSpec.length != C.LENGTH_UNSET.toLong()) dataSpec.length
                else size?.minus(skip) ?: C.LENGTH_UNSET.toLong()
            val input = response.inputStream
            stream = input
            // A progressive server may ignore Range, even for an extractor's initial MP4 seek.
            if (skip > 0) {
                val discard = ByteArray(8192)
                var left = skip
                while (left > 0) {
                    if (Thread.currentThread().isInterrupted) throw InterruptedIOException()
                    val count = input.read(discard, 0, minOf(left, discard.size.toLong()).toInt())
                    if (count < 0) throw SourceFailure("network")
                    left -= count
                }
            }
        }
        opened = true
        transferStarted(dataSpec)
        remaining
    }

    private fun connect(spec: DataSpec): HttpsURLConnection {
        var url = address
        repeat(4) {
            val response = url.toURL().openConnection() as HttpsURLConnection
            connection = response
            response.instanceFollowRedirects = false
            response.useCaches = false
            response.connectTimeout = 8_000
            response.readTimeout = 12_000
            response.setRequestProperty("Accept-Encoding", "identity")
            HttpUtil.buildRangeRequestHeader(spec.position, spec.length)?.let { response.setRequestProperty("Range", it) }
            when (response.responseCode) {
                301, 302, 303, 307, 308 -> {
                    val location = response.getHeaderField("Location") ?: throw SourceFailure("unsupported")
                    response.disconnect()
                    connection = null
                    // A stable library address may mint a temporary, signed delivery URL.
                    // Never persist it; each reopen starts at the original address.
                    url = directAudioUri(url.resolve(location).toString(), redirect = true)
                        ?: throw SourceFailure("unsupported")
                }
                else -> return response
            }
        }
        throw SourceFailure("unsupported")
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (remaining == 0L) return C.RESULT_END_OF_INPUT
        val amount = if (remaining < 0) length else minOf(remaining, length.toLong()).toInt()
        val count = network { checkNotNull(stream).read(buffer, offset, amount) }
        if (count < 0) {
            if (remaining > 0L) throw SourceFailure("network")
            return C.RESULT_END_OF_INPUT
        }
        if (remaining > 0L) remaining -= count
        bytesTransferred(count)
        return count
    }

    override fun close() {
        val input = stream
        stream = null
        try {
            network { input?.close() }
        } finally {
            connection?.disconnect()
            connection = null
            if (opened) transferEnded()
            opened = false
            remaining = C.LENGTH_UNSET.toLong()
        }
    }

    private inline fun <T> network(block: () -> T): T = try {
        block()
    } catch (failure: SourceFailure) {
        throw failure
    } catch (_: IOException) {
        throw SourceFailure("network")
    } catch (_: IllegalArgumentException) {
        throw SourceFailure("unsupported")
    } catch (_: SecurityException) {
        throw SourceFailure("permission")
    }
}
