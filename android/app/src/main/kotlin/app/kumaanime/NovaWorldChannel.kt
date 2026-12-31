package app.kumaanime

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.Messenger
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class NovaWorldChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val beforeLaunch: () -> Unit,
) {
    private val channel = MethodChannel(messenger, "kumaanime.app/nova_world")
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var previousOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
    private var pipe: NovaWorldPipe? = null
    private var closing = false
    private val startupTimeout = Runnable { abort() }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(BuildConfig.NOVA_GODOT)
                "open" -> open(result)
                "message" -> {
                    val socket = pipe
                    val json = call.arguments as? String
                    if (socket == null || json == null || closing) {
                        result.error("unavailable", "Nova World tidak terhubung.", null)
                    } else {
                        socket.send(json)
                        result.success(null)
                    }
                }
                "close" -> {
                    closing = true
                    abort()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun open(result: MethodChannel.Result) {
        if (!BuildConfig.NOVA_GODOT || pending != null || activity.isFinishing) {
            result.error("unavailable", "Nova World tidak dapat dibuka.", null)
            return
        }
        pending = result
        previousOrientation = activity.requestedOrientation
        closing = false
        // Intents cannot carry file descriptors. A per-launch Messenger receives
        // one endpoint from the unexported game activity after it starts.
        val connect = Messenger(Handler(Looper.getMainLooper()) { message ->
            val socket = message.obj as? ParcelFileDescriptor ?: return@Handler false
            if (pending !== result || closing || pipe != null) {
                socket.close()
            } else {
                main.removeCallbacks(startupTimeout)
                pipe = NovaWorldPipe(socket, { channel.invokeMethod("message", it) }, ::abort)
            }
            true
        })
        try {
            beforeLaunch()
            val intent = Intent().setClassName(activity, "app.kumaanime.NovaWorldActivity")
                .putExtra(NovaWorldPipe.EXTRA_CONNECT, connect)
                .addFlags(Intent.FLAG_ACTIVITY_NO_USER_ACTION)
            activity.startActivityForResult(intent, REQUEST_GAME)
            main.postDelayed(startupTimeout, 30_000)
        } catch (error: RuntimeException) {
            pending = null
            result.error("launch_failed", "Nova World tidak dapat dibuka.", null)
        }
    }

    private fun abort() {
        if (pending == null) return
        main.removeCallbacks(startupTimeout)
        // Once connected, EOF closes the other endpoint. Do not race a child's
        // normal finish() with a second finishActivity() from the parent.
        val socket = pipe
        pipe = null
        if (socket != null) socket.close() else activity.finishActivity(REQUEST_GAME)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_GAME) return false
        val result = pending ?: return true
        pending = null
        main.removeCallbacks(startupTimeout)
        pipe?.close()
        pipe = null
        if (activity.requestedOrientation != previousOrientation) {
            activity.requestedOrientation = previousOrientation
        }
        when {
            closing -> result.success(false)
            resultCode != Activity.RESULT_OK -> result.error(
                "interrupted", "Nova World terhenti. Buka kembali perjalananmu.", null)
            else -> result.success(data?.getBooleanExtra(NovaWorldPipe.EXTRA_LOGOUT, false) == true)
        }
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        abort()
        pending = null
    }

    private companion object {
        const val REQUEST_GAME = 0x4e57
    }
}
