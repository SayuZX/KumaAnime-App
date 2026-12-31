package app.kumaanime

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class YoutubeMusicIdentityTest {
    private val video = "abc-123_XYZ"
    private val watch = "https://music.youtube.com/watch?v=$video"

    @Test fun acceptsExactIdOrUnambiguousProviderWatchUri() {
        assertTrue(matchesYoutubeTrack(video, video, null))
        assertTrue(matchesYoutubeTrack(video, null, "$watch&list=PL123"))
        assertTrue(matchesYoutubeTrack(video, "https://www.youtube.com/watch?list=PL123&v=$video", watch))
    }

    @Test fun refusesToControlAnotherSongEvenIfOneIdentifierMatches() {
        assertFalse(matchesYoutubeTrack(video, null, null))
        assertFalse(matchesYoutubeTrack(video, "opaque-id", watch))
        assertFalse(matchesYoutubeTrack(video, video, "https://music.youtube.com/watch?v=other-id123"))
        assertFalse(matchesYoutubeTrack(video, video, "$watch&v=anotherSong"))
        assertFalse(matchesYoutubeTrack(video, video, "$watch&%76=anotherSong"))
        assertFalse(matchesYoutubeTrack(video, "$watch&v=$video", null))
    }

    @Test fun rejectsNonProviderAndMalformedMediaUris() {
        for (uri in listOf(
            "http://music.youtube.com/watch?v=$video",
            "https://music.youtube.com@other.example/watch?v=$video",
            "https://music.youtube.com.evil.example/watch?v=$video",
            "https://youtube.com/watch/../watch?v=$video",
            "https://youtube.com/watch?list=PL123#v=$video",
            "$watch&list=%",
            "content://media/$video",
        )) assertFalse(uri, matchesYoutubeTrack(video, video, uri))
    }
}
