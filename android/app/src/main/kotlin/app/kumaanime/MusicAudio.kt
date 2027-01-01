package app.kumaanime

import android.content.Context
import android.os.Handler
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import app.kumaanime.spatial.AudioProcessingPipeline

/** One engine-owned selection. Commands and callbacks run on the Flutter platform thread. */
internal class MusicAudio(
    val request: Long,
    private val handler: Handler,
    private val pipeline: AudioProcessingPipeline,
    private val visible: () -> Boolean,
    private val send: (Map<String, Any>) -> Unit
) : Player.Listener {
    private lateinit var player: ExoPlayer
    private var started = false
    private var wantPlay = false
    private var terminal = false
    private var pendingSeek: Long? = null
    private val progress = Runnable { report() }

    fun connect(context: Context, source: ProgressiveMediaSource) {
        val attributes = AudioAttributes.Builder().setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build()
        // audio_session owns focus and unplug policy; audio_service owns the media session.
        player = ExoPlayer.Builder(context, pipeline.audioOnly(context))
            .setAudioAttributes(attributes, false)
            .setHandleAudioBecomingNoisy(false)
            .setUsePlatformDiagnostics(false)
            .build()
        pipeline.bind(player)
        player.addListener(this)
        player.setMediaSource(source)
    }

    fun play(): Boolean {
        if (terminal) return false
        wantPlay = true
        if (!started) {
            started = true
            player.prepare()
        } else {
            advance()
        }
        return true
    }

    fun pause() {
        if (terminal || !wantPlay) return
        wantPlay = false
        player.pause()
        scheduleReport()
    }

    fun seek(position: Long): Boolean {
        if (terminal) return false
        if (player.isCurrentMediaItemSeekable) {
            pendingSeek = null
            player.seekTo(position.coerceAtMost(player.duration.takeIf { it > 0 } ?: position))
        } else if (player.playbackState == Player.STATE_READY) {
            return false
        } else {
            pendingSeek = position
        }
        return true
    }

    fun volume(value: Double): Boolean {
        if (terminal || value !in 0.0..1.0) return false
        player.volume = value.toFloat()
        return true
    }

    fun rate(value: Double): Boolean {
        if (terminal || value !in 0.25..2.0) return false
        player.setPlaybackSpeed(value.toFloat())
        return true
    }

    override fun onPlayerError(error: PlaybackException) = fail(musicPlaybackError(error))

    override fun onEvents(player: Player, events: Player.Events) {
        if (terminal || !started) return
        if (events.containsAny(Player.EVENT_TRACKS_CHANGED, Player.EVENT_PLAYBACK_STATE_CHANGED,
                Player.EVENT_TIMELINE_CHANGED)) advance()
        if (events.containsAny(Player.EVENT_PLAYBACK_STATE_CHANGED, Player.EVENT_IS_PLAYING_CHANGED,
                Player.EVENT_POSITION_DISCONTINUITY, Player.EVENT_AUDIO_SESSION_ID,
                Player.EVENT_TIMELINE_CHANGED, Player.EVENT_PLAYBACK_PARAMETERS_CHANGED)) scheduleReport()
    }

    private fun advance() {
        val tracks = player.currentTracks
        if (tracks.containsType(C.TRACK_TYPE_VIDEO)) return fail("unsupported")
        if (!tracks.isTypeSelected(C.TRACK_TYPE_AUDIO)) {
            if (player.playbackState == Player.STATE_READY || player.playbackState == Player.STATE_ENDED) {
                fail("unsupported")
            }
            return
        }
        // A MIME label is not proof of audio-only content. Never start sound before inspecting tracks.
        pendingSeek?.let {
            if (!player.isCurrentMediaItemSeekable && player.playbackState != Player.STATE_READY) return
            pendingSeek = null
            if (player.isCurrentMediaItemSeekable) seek(it)
        }
        if (wantPlay && !player.playWhenReady && player.playbackState != Player.STATE_ENDED) player.play()
    }

    private fun scheduleReport() {
        if (terminal || !started) return
        handler.removeCallbacks(progress)
        handler.post(progress)
    }

    private fun report() {
        if (terminal || !started) return
        when {
            player.playbackState == Player.STATE_ENDED -> {
                terminal = true
                emit("ended")
            }
            !wantPlay -> emit("paused")
            player.isPlaying -> {
                emit("playing")
                handler.postDelayed(progress, if (visible()) 500L else 4_000L)
            }
            else -> emit("buffering")
        }
    }

    private fun fail(reason: String) {
        if (terminal) return
        terminal = true
        handler.removeCallbacks(progress)
        emit("unavailable", reason)
        player.stop()
    }

    private fun emit(state: String, error: String? = null) {
        send(buildMap {
            put("request", request)
            put("musicState", state)
            put("position", player.currentPosition.coerceAtLeast(0))
            put("duration", player.duration.takeIf { it >= 0 } ?: -1L)
            put("seekable", player.isCurrentMediaItemSeekable)
            put("sessionId", player.audioSessionId.coerceAtLeast(0))
            put("rate", player.playbackParameters.speed.toDouble())
            if (error != null) put("error", error)
        })
    }

    fun close() {
        terminal = true
        handler.removeCallbacks(progress)
        if (::player.isInitialized) {
            player.removeListener(this)
            player.release()
        }
        pipeline.close()
    }
}
