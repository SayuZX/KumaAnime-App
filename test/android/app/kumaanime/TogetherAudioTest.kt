package app.kumaanime

import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TogetherAudioTest {
    private fun frame(value: Float): ByteBuffer {
        val samples = ByteBuffer.allocateDirect(480 * 4).order(ByteOrder.nativeOrder())
        repeat(480) { samples.putFloat(it * 4, value) }
        return samples
    }

    @Test fun sensitivityDoesNotWrapAtTheAudioCeiling() {
        val audio = TogetherAudio()
        audio.gain = 2f
        val samples = frame(24576f)
        samples.putFloat(0, -24576f)
        samples.putFloat(4, 500f)
        audio.process(3, 480, samples)
        assertEquals(-32768f, samples.getFloat(0), 0f)
        assertEquals(1000f, samples.getFloat(4), 0f)
        assertEquals(32767f, samples.getFloat(8), 0f)
    }

    @Test fun isolationAttenuatesRoomNoiseAndReopensForSpeech() {
        val audio = TogetherAudio()
        audio.isolate = true
        val quiet = frame(18f)
        audio.process(3, 480, quiet)
        assertTrue(quiet.getFloat(479 * 4) < 2f)
        val speech = frame(4000f)
        audio.process(3, 480, speech)
        assertTrue(speech.getFloat(479 * 4) > 3900f)
        val consonant = frame(18f)
        audio.process(3, 480, consonant)
        assertEquals(18f, consonant.getFloat(479 * 4), 0f)
    }
}
