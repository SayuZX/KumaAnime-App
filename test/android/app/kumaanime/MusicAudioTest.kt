package app.kumaanime

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MusicAudioTest {
    @Test fun pauseAndResumeCannotReassignOrReopenRetiredSelections() {
        val owner = MusicSelection()
        assertTrue(owner.acquire(40, false))
        assertTrue(owner.acquire(41, true))
        assertFalse(owner.owns(40))
        assertFalse(owner.acquire(40, false))
        assertFalse(owner.acquire(41, false))
        assertTrue(owner.acquire(41, true))
        owner.close()
        assertFalse(owner.acquire(41, true))
        assertTrue(owner.acquire(42, false))
    }

    @Test fun staleLaunchCannotConsumeAnUnconfirmedProviderHandoff() {
        val owner = MusicSelection()
        assertTrue(owner.acquire(20, false))
        assertTrue(owner.acquire(21, true))
        assertTrue(owner.acquire(22, true))
        owner.handoffFailed()
        assertFalse(owner.confirm(21))
        assertFalse(owner.confirm(22))
        assertFalse(owner.acquire(22, true))
        assertTrue(owner.acquire(23, true))
        assertTrue(owner.confirm(23))
    }

    @Test fun validatesDirectFilesAndResolvedRedirectsWithTheSameRules() {
        val file = directAudioUri("https://cdn.example:443/album/My%20Song.M4A")!!
        assertNotNull(directAudioUri(file.resolve("../track.webm").toString()))
        for (location in listOf(
            "http://cdn.example/track.mp3", "file:///tmp/audio.mp3", "content://media/track.mp3",
            "//youtube.com/video.aac", "//Music.YOUTUBE.com./file.m4a", "//youtu.be/clip.mp3",
            "//r3---sn.example.googlevideo.com/audio.ogg", "//www.youtube-nocookie.com/song.wav",
            "//user:password@cdn.example/song.flac", "//cdn.example:444/track.oga",
            "//127.0.0.1/loopback.mp3", "//localhost/track.mp3", "//[::1]/track.mp3",
            "//youtubei.googleapis.com/track.mp3", "//ytimg.com/album.oga",
            "playlist.m3u8", "page.html?name=audio.mp3", "track.mp3?token=temporary", "track.mp3#part",
        )) assertNull(location, directAudioUri(file.resolve(location).toString()))
        assertNull(directAudioUri("https://cdn.example/file%xx.mp3"))
    }

    @Test fun expiringDeliveryUrlsAreAllowedOnlyOnValidatedRedirects() {
        val cdn = "https://audio.example/track.ogg?expires=123"
        assertNull(directAudioUri(cdn))
        assertEquals("expires=123", directAudioUri(cdn, redirect = true)?.query)
        assertNull(directAudioUri("https://media.googlevideo.com/track.ogg?expires=123", redirect = true))
        assertNull(directAudioUri("http://cdn.example/file.mp3?a=1", redirect = true))
    }

    @Test fun rejectsPlaylistAndVideoContentEvenBehindAudioFileNames() {
        assertTrue(isAudioDocument("audio/mpeg; charset=binary"))
        assertTrue(isAudioDocument("application/ogg"))
        for (type in listOf(null, "video/mp4", "video/webm", "audio/x-mpegurl", "audio/x-scpls", "text/html")) {
            assertFalse(isAudioDocument(type))
        }
    }

    @Test fun distinguishesExpiredFilesFromTransientFailures() {
        for (code in listOf(401, 403, 404, 410)) assertEquals("expired", musicHttpError(code))
        for (code in listOf(408, 429, 500, 503)) assertEquals("network", musicHttpError(code))
        assertEquals("unsupported", musicHttpError(415))
    }
}
