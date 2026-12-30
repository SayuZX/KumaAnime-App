package app.kumaanime.spatial;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Run on a host JVM with the compiled Kotlin object and host-built JNI library. */
public final class SpatialJniTest {
    public static void main(String[] args) {
        var renderer = SpatialAudioProcessor.INSTANCE;
        if (!renderer.getAvailable()) throw new AssertionError("Native library unavailable");
        assert renderer.create(48000, 6) == 0;
        assert renderer.create(22050, 2) == 0;
        for (int rate : new int[] {32000, 44100, 48000, 88200, 96000}) {
            long handle = renderer.create(rate, 2);
            assert handle != 0;
            try {
                var pcm = ByteBuffer.allocateDirect(4096).order(ByteOrder.nativeOrder());
                pcm.putShort(0, (short) 16000);
                assert renderer.process(handle, pcm, 4096) == 0 && pcm.getShort(0) == 16000;
                assert renderer.process(handle, pcm, 4100) < 0;
                assert renderer.process(handle, pcm, 3) < 0;
                assert renderer.process(handle, ByteBuffer.allocate(8), 8) < 0;
                renderer.configure(handle, new float[]{.86f,1.12f,0,0,57,.85f,-1,0});
                renderer.flush(handle);
                assert renderer.process(handle, pcm, 4096) == 1;
                int peak = 0, frame = 0;
                for (int i = 0; i < 1024; i++) {
                    int magnitude = Math.abs(pcm.getShort(4*i + 2));
                    if (magnitude > peak) { peak = magnitude; frame = i; }
                }
                assert peak > 50 && frame > 0 && frame < rate / 1000;
                System.out.printf("JNI %d Hz: far channel %d at frame %d%n", rate, peak, frame);
                renderer.configure(handle, new float[8]);
                for (int block = 0; block < 3; block++) renderer.process(handle, pcm, 4096);
                pcm.putInt(0, 0x7fff8000);
                assert renderer.process(handle, pcm, 4096) == 0 && pcm.getInt(0) == 0x7fff8000;
            } finally {
                renderer.destroy(handle);
            }
        }
    }
}
