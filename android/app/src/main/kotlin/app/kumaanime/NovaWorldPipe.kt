package app.kumaanime

import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.Closeable
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.util.concurrent.Executors
import kotlin.concurrent.thread

// Only a socket descriptor crosses Binder. In particular, neither a Firebase token,
// the legacy snapshot nor a multi-megabyte JPEG belongs in an Intent or a Bundle.
internal class NovaWorldPipe(
    private val socket: ParcelFileDescriptor,
    private val receive: (String) -> Unit,
    private val disconnected: () -> Unit,
) : Closeable {
    private val main = Handler(Looper.getMainLooper())
    private val writer = Executors.newSingleThreadExecutor()
    private val output = DataOutputStream(ParcelFileDescriptor.AutoCloseOutputStream(socket))
    private var closed = false

    init {
        val input = DataInputStream(ParcelFileDescriptor.AutoCloseInputStream(socket))
        thread(name = "Nova World reader") {
            try {
                while (true) {
                    val length = input.readInt()
                    if (length !in 1..MAX_BYTES) break
                    val bytes = ByteArray(length)
                    input.readFully(bytes)
                    val json = String(bytes, Charsets.UTF_8)
                    main.post { if (!closed) receive(json) }
                }
            } catch (_: IOException) {
                // EOF also covers a dead companion process.
            } finally {
                main.post { if (!closed) disconnected() }
            }
        }
    }

    fun send(json: String) {
        if (closed) return
        writer.execute {
            try {
                val bytes = json.toByteArray(Charsets.UTF_8)
                if (bytes.size !in 1..MAX_BYTES) throw IOException("Invalid Nova message size")
                output.writeInt(bytes.size)
                output.write(bytes)
            } catch (_: IOException) {
                main.post { if (!closed) disconnected() }
            }
        }
    }

    override fun close() {
        if (closed) return
        closed = true
        writer.shutdownNow()
        try {
            Os.shutdown(socket.fileDescriptor, OsConstants.SHUT_RDWR)
        } catch (_: ErrnoException) {
            // The other process may already have closed the socket.
        } finally {
            socket.close()
        }
    }

    companion object {
        const val EXTRA_CONNECT = "app.kumaanime.nova.CONNECT"
        const val EXTRA_LOGOUT = "app.kumaanime.nova.LOGOUT"
        const val MAX_BYTES = 3 * 1024 * 1024
    }
}
