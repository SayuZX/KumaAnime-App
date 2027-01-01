package app.kumaanime

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaMetadata
import android.media.browse.MediaBrowser
import android.media.session.MediaController
import android.media.session.PlaybackState
import android.net.Uri
import android.os.BadParcelableException
import android.os.Handler
import android.os.SystemClock
import android.service.media.MediaBrowserService
import io.flutter.plugin.common.MethodChannel
import java.net.URI
import java.net.URISyntaxException

/** One selection. An exported browser is not a grant: the provider can reject any connection or action. */
internal class YoutubeMusicSession(
    private val context: Context,
    private val handler: Handler,
    val request: Long,
    private val videoId: String,
    private val isVisible: () -> Boolean,
    private val send: (Map<String, Any>) -> Unit
) {
    private enum class Phase { CONNECTING, READY, STARTING, ACTIVE, BUFFERING, PAUSED, CLOSED }

    private var phase = Phase.CONNECTING
    private var connection: MethodChannel.Result? = null
    private var browser: MediaBrowser? = null
    private var controller: MediaController? = null
    private var matched = false
    private var playableId: String? = null
    private var pausing = false
    private var pauseSent = false
    private val pauseResults = mutableListOf<MethodChannel.Result>()
    private var retired: ((Boolean) -> Unit)? = null
    private var unconfirmed = false
    private val deadline = Runnable { unavailable() }
    private var playingState: PlaybackState? = null
    private var playingDuration = -1L

    // MediaController reports transitions, not a ticking clock. Use its last confirmed
    // timestamp instead of querying the remote Binder on every UI progress tick.
    private val progress = object : Runnable {
        override fun run() {
            val state = playingState ?: return
            if (browser?.isConnected != true) return unavailable()
            val position = state.currentPosition(SystemClock.elapsedRealtime(), playingDuration)
            emit("playing", position, playingDuration, state.supports(PlaybackState.ACTION_SEEK_TO))
            if (position >= 0 && (playingDuration < 0 || position < playingDuration)) {
                handler.postDelayed(this, if (isVisible()) 1_000L else 4_000L)
            }
        }
    }

    private fun stopProgress() {
        playingState = null
        handler.removeCallbacks(progress)
    }

    private val callback = object : MediaController.Callback() {
        override fun onSessionDestroyed() = unavailable()
        override fun onMetadataChanged(metadata: MediaMetadata?) = update()
        override fun onPlaybackStateChanged(state: PlaybackState?) = update()
    }

    private val connectionCallback = object : MediaBrowser.ConnectionCallback() {
        override fun onConnectionFailed() = unavailable()
        override fun onConnectionSuspended() = unavailable()

        override fun onConnected() {
            if (phase != Phase.CONNECTING) return
            val service = browser ?: return unavailable()
            val connected = withProvider {
                val session = MediaController(context, service.sessionToken)
                val state = session.playbackState ?: return@withProvider false
                if (session.packageName != PACKAGE || state.state == PlaybackState.STATE_ERROR) return@withProvider false
                session.registerCallback(callback, handler)
                controller = session
                when {
                    state.supports(PlaybackState.ACTION_PLAY_FROM_URI) ||
                        (matches(session.metadata) && (state.state == PlaybackState.STATE_PLAYING &&
                            state.supports(PlaybackState.ACTION_PAUSE) ||
                            state.state == PlaybackState.STATE_PAUSED && state.supports(PlaybackState.ACTION_PLAY))) -> ready()
                    state.supports(PlaybackState.ACTION_PLAY_FROM_MEDIA_ID) -> {
                        // Only use a media ID the connected service confirms is playable.
                        service.getItem(videoId, object : MediaBrowser.ItemCallback() {
                            override fun onError(mediaId: String) = unavailable()
                            override fun onItemLoaded(item: MediaBrowser.MediaItem?) {
                                if (phase != Phase.CONNECTING) return
                                if (item == null || !item.isPlayable || item.mediaId != videoId ||
                                    !matchesYoutubeTrack(videoId, item.mediaId, item.description.mediaUri?.toString())) {
                                    return unavailable()
                                }
                                playableId = item.mediaId
                                ready()
                            }
                        })
                    }
                    else -> return@withProvider false
                }
                true
            }
            if (!connected) unavailable()
        }
    }

    private fun ready() {
        handler.removeCallbacks(deadline)
        phase = Phase.READY
        connection?.success(null)
        connection = null
    }

    @Suppress("DEPRECATION")
    fun connect(result: MethodChannel.Result) {
        connection = result
        val started = withProvider {
            val intent = Intent(MediaBrowserService.SERVICE_INTERFACE).setPackage(PACKAGE)
            val info = context.packageManager.resolveService(intent, 0)?.serviceInfo
                ?: return@withProvider false
            if (info.packageName != PACKAGE || !info.exported || !info.enabled ||
                info.permission?.let { context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED } == true
            ) return@withProvider false
            val component = ComponentName(info.packageName, info.name)
            val client = MediaBrowser(context, component, connectionCallback, null)
            browser = client
            handler.postDelayed(deadline, 4_000L)
            client.connect()
            true
        }
        if (!started) unavailable()
    }

    fun play(): Boolean {
        val session = controller ?: return false
        if (browser?.isConnected != true || pausing || (phase != Phase.READY && phase != Phase.PAUSED)) return false
        return withProvider {
            val state = session.playbackState ?: return@withProvider false
            val current = matches(session.metadata)
            if (matched && !current) return@withProvider false
            if (state.state == PlaybackState.STATE_PLAYING && current) {
                if (!state.supports(PlaybackState.ACTION_PAUSE)) return@withProvider false
                phase = Phase.ACTIVE
                matched = true
                update()
                return@withProvider phase == Phase.ACTIVE
            }
            if (state.state != PlaybackState.STATE_NONE && state.state != PlaybackState.STATE_STOPPED &&
                state.state != PlaybackState.STATE_PAUSED) return@withProvider false
            val verifiedId = playableId
            when {
                current && state.state == PlaybackState.STATE_PAUSED && state.supports(PlaybackState.ACTION_PLAY) ->
                    session.transportControls.play()
                state.supports(PlaybackState.ACTION_PLAY_FROM_URI) ->
                    session.transportControls.playFromUri(watchUri(videoId), null)
                verifiedId != null && state.supports(PlaybackState.ACTION_PLAY_FROM_MEDIA_ID) ->
                    session.transportControls.playFromMediaId(verifiedId, null)
                else -> return@withProvider false
            }
            phase = Phase.STARTING
            matched = current
            pauseSent = false
            handler.postDelayed(deadline, 8_000L)
            true
        }
    }

    fun seek(milliseconds: Long): Boolean {
        val session = controller ?: return false
        if (browser?.isConnected != true || milliseconds < 0 || pausing || !matched ||
            (phase != Phase.ACTIVE && phase != Phase.BUFFERING && phase != Phase.PAUSED)) return false
        return withProvider {
            val state = session.playbackState ?: return@withProvider false
            if (state.state != PlaybackState.STATE_PLAYING && state.state != PlaybackState.STATE_PAUSED &&
                state.state != PlaybackState.STATE_BUFFERING) return@withProvider false
            val metadata = session.metadata ?: return@withProvider false
            val duration = metadata.getLong(MediaMetadata.METADATA_KEY_DURATION)
            if (!state.supports(PlaybackState.ACTION_SEEK_TO) || (duration > 0 && milliseconds > duration) ||
                !matches(metadata)) return@withProvider false
            session.transportControls.seekTo(milliseconds)
            true
        }
    }

    fun pause(result: MethodChannel.Result? = null) {
        if (phase == Phase.PAUSED) {
            result?.success(null)
            return
        }
        if (phase != Phase.STARTING && phase != Phase.ACTIVE && phase != Phase.BUFFERING) {
            close()
            result?.error("music_unavailable", "No active YouTube Music session", null)
            return
        }
        if (result != null) pauseResults.add(result)
        if (pausing) return
        pausing = true
        stopProgress()
        handler.removeCallbacks(deadline)
        handler.postDelayed(deadline, 2_500L)
        // A start is asynchronous. If still loading the previous item, wait for an exact match.
        update()
    }

    private fun update() {
        val session = controller ?: return
        if (phase == Phase.CONNECTING || phase == Phase.READY) return
        if (browser?.isConnected != true) return unavailable()
        val accepted = withProvider {
            val state = session.playbackState ?: return@withProvider false
            if (state.state == PlaybackState.STATE_ERROR) return@withProvider false
            val metadata = session.metadata
            if (metadata == null || !matches(metadata)) {
                // An idle browser can still expose its previous item while processing playFromUri.
                return@withProvider !matched && phase == Phase.STARTING
            }
            matched = true
            val duration = metadata.getLong(MediaMetadata.METADATA_KEY_DURATION).takeIf { it > 0 } ?: -1L
            val seekable = state.supports(PlaybackState.ACTION_SEEK_TO)
            val playing = state.state == PlaybackState.STATE_PLAYING
            val buffering = state.state == PlaybackState.STATE_BUFFERING || state.state == PlaybackState.STATE_CONNECTING
            if (playing || buffering) {
                if (pausing) {
                    if (!pauseSent) {
                        if (!state.supports(PlaybackState.ACTION_PAUSE)) return@withProvider buffering
                        session.transportControls.pause()
                        pauseSent = true
                    }
                    return@withProvider true
                }
                stopProgress()
                if (playing) {
                    if (!state.supports(PlaybackState.ACTION_PAUSE)) return@withProvider false
                    // A headset or the provider's controls can resume an acknowledged pause.
                    phase = Phase.ACTIVE
                    handler.removeCallbacks(deadline)
                    playingState = state
                    playingDuration = duration
                    progress.run()
                } else {
                    if (phase == Phase.ACTIVE || phase == Phase.PAUSED) {
                        phase = Phase.BUFFERING
                        handler.postDelayed(deadline, 15_000L)
                    }
                    emit("buffering", state.position, duration, seekable)
                }
                return@withProvider true
            }
            // Metadata and transport state may arrive separately. A stale PAUSED/STOPPED
            // snapshot is not an acknowledgement of a new play request.
            if (phase == Phase.STARTING && !pauseSent) return@withProvider true
            stopProgress()
            handler.removeCallbacks(deadline)
            if (state.state != PlaybackState.STATE_PAUSED && state.state != PlaybackState.STATE_STOPPED) {
                return@withProvider false
            }
            if ((phase == Phase.ACTIVE || phase == Phase.BUFFERING) && !pausing &&
                duration > 0 && state.position >= duration) {
                emit("ended", state.position, duration, seekable)
                disconnect()
            } else {
                phase = Phase.PAUSED
                pausing = false
                pauseSent = false
                emit("paused", state.position, duration, seekable)
                pauseResults.forEach { it.success(null) }
                pauseResults.clear()
                if (retired != null) disconnect()
            }
            true
        }
        if (!accepted) unavailable()
    }

    private fun PlaybackState.currentPosition(now: Long, duration: Long): Long {
        if (position < 0 || lastPositionUpdateTime !in 1L..now || !playbackSpeed.isFinite() || playbackSpeed <= 0f) {
            return position
        }
        val elapsed = (now - lastPositionUpdateTime) * playbackSpeed.toDouble()
        val updated = (position + elapsed).toLong()
        return if (duration > 0) updated.coerceAtMost(duration) else updated
    }

    private fun PlaybackState.supports(action: Long) = actions and action != 0L

    private fun matches(metadata: MediaMetadata?): Boolean = metadata != null && matchesYoutubeTrack(
        videoId,
        metadata.getString(MediaMetadata.METADATA_KEY_MEDIA_ID),
        metadata.getString(MediaMetadata.METADATA_KEY_MEDIA_URI)
    )

    private fun emit(state: String, position: Long, duration: Long, seekable: Boolean) {
        send(mapOf("request" to request, "musicState" to state, "position" to position,
            "duration" to duration, "seekable" to seekable))
    }

    private fun unavailable() {
        if (phase == Phase.CLOSED) return
        val notify = connection == null
        unconfirmed = pausing || phase == Phase.STARTING
        close()
        if (notify) emit("unavailable", -1L, -1L, false)
    }

    /** A playFromUri launch can still be resolving the previous song. Keep observing it until
     * the exact item acknowledges pause, the provider disconnects, or its start deadline expires. */
    fun retire(done: (Boolean) -> Unit) {
        if (phase == Phase.CLOSED) return done(!unconfirmed)
        retired = done
        when (phase) {
            Phase.ACTIVE, Phase.BUFFERING, Phase.STARTING -> {
                pause()
                if (phase == Phase.STARTING) {
                    handler.removeCallbacks(deadline)
                    handler.postDelayed(deadline, 8_000L)
                }
            }
            else -> close()
        }
    }

    fun close() {
        if (phase == Phase.CLOSED) return
        val session = controller
        if (session != null && !pauseSent && browser?.isConnected == true &&
            (phase == Phase.STARTING || phase == Phase.ACTIVE || phase == Phase.BUFFERING || phase == Phase.PAUSED)) {
            withProvider {
                val state = session.playbackState ?: return@withProvider false
                if ((state.state == PlaybackState.STATE_PLAYING || state.state == PlaybackState.STATE_BUFFERING ||
                    state.state == PlaybackState.STATE_CONNECTING) &&
                    state.supports(PlaybackState.ACTION_PAUSE) && matches(session.metadata)) {
                    session.transportControls.pause()
                }
                true
            }
        }
        disconnect()
    }

    private fun disconnect() {
        phase = Phase.CLOSED
        pausing = false
        handler.removeCallbacks(deadline)
        stopProgress()
        withProvider { controller?.unregisterCallback(callback); true }
        controller = null
        withProvider { browser?.disconnect(); true }
        browser = null
        connection?.error("music_unavailable", "YouTube Music remote unavailable", null)
        connection = null
        pauseResults.forEach { it.error("music_unavailable", "YouTube Music pause not confirmed", null) }
        pauseResults.clear()
        val done = retired
        retired = null
        done?.invoke(!unconfirmed)
    }

    private inline fun withProvider(block: () -> Boolean): Boolean = try {
        block()
    } catch (_: SecurityException) {
        false
    } catch (_: BadParcelableException) {
        false
    } catch (_: IllegalStateException) {
        false
    } catch (_: IllegalArgumentException) {
        false
    }

    companion object {
        const val PACKAGE = "com.google.android.apps.youtube.music"
        fun watchUri(videoId: String): Uri = Uri.parse("https://music.youtube.com/watch?v=$videoId")
    }
}

/** Every supplied identifier must agree; a title, opaque ID or ambiguous URI is not proof. */
internal fun matchesYoutubeTrack(videoId: String, id: String?, mediaUri: String?): Boolean {
    if (id.isNullOrEmpty() && mediaUri.isNullOrEmpty()) return false
    if (!id.isNullOrEmpty() && id != videoId && !matchesWatchUri(videoId, id)) return false
    return mediaUri.isNullOrEmpty() || matchesWatchUri(videoId, mediaUri)
}

private fun matchesWatchUri(videoId: String, value: String): Boolean {
    val uri = try {
        URI(value)
    } catch (_: URISyntaxException) {
        return false
    }
    if (uri.scheme != "https" || uri.rawPath != "/watch") return false
    when (uri.rawAuthority) {
        "music.youtube.com", "www.youtube.com", "youtube.com" -> Unit
        else -> return false
    }
    val query = uri.rawQuery ?: return false
    var found = false
    for (parameter in query.splitToSequence('&')) {
        val key = parameter.substringBefore('=')
        if ('%' in key) return false
        if (key != "v") continue
        if (found || parameter.substringAfter('=', "") != videoId) return false
        found = true
    }
    return found
}
