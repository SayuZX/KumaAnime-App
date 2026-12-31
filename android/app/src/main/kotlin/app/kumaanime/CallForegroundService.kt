package app.kumaanime

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ResultReceiver
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Runs on the main looper, alongside the engine's platform channel. Changes to
 * mic, route and phase update the existing notification without re-starting a
 * microphone/camera service while the app is no longer visible. */
class CallForegroundService : Service() {
    companion object {
        private var current: CallForegroundService? = null
        private var owner: String? = null
        var onAction: ((String, String) -> Unit)? = null

        private fun state(call: MethodCall) = Bundle().apply {
            for ((key, value) in call.arguments<Map<String, Any>>().orEmpty()) {
                when (value) {
                    is String -> putString(key, value)
                    is Boolean -> putBoolean(key, value)
                    is Number -> putLong(key, value.toLong())
                }
            }
        }

        fun start(context: Context, call: MethodCall, result: MethodChannel.Result) {
            val data = state(call)
            val id = requireNotNull(data.getString("id"))
            if (owner != null && owner != id) {
                result.success(false)
                return
            }
            // Change types on the running service. Starting a second FGS from
            // the background can fail when Android revokes screen capture.
            current?.let { service ->
                result.success(service.promote(data))
                return
            }
            owner = id
            val ready = object : ResultReceiver(Handler(Looper.getMainLooper())) {
                override fun onReceiveResult(code: Int, resultData: Bundle?) {
                    result.success(code == 1 && owner == id)
                }
            }
            val intent = Intent(context, CallForegroundService::class.java)
                .putExtra("state", data).putExtra("result", ready)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (error: RuntimeException) {
                Log.w("NChatCall", "Cannot acquire foreground media: ${error.javaClass.simpleName}")
                owner = null
                result.success(false)
            }
        }

        fun update(call: MethodCall): Boolean {
            val service = current ?: return false
            if (owner != call.argument<String>("id") || owner == null) return false
            if (call.method == "avatar") {
                if (!service.data.getBoolean("showAvatar")) return false
                val bytes = call.argument<ByteArray>("png") ?: return false
                service.avatar = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return false
            } else {
                service.data = state(call)
                if (!service.data.getBoolean("showAvatar")) service.avatar = null
            }
            return try {
                service.notification.update(service.data, service.avatar)
                true
            } catch (error: SecurityException) {
                Log.w("NChatCall", "Call notification unavailable: ${error.javaClass.simpleName}")
                false
            }
        }

        fun stop(context: Context, id: String? = owner): Boolean {
            if (id == null || id != owner) return false
            owner = null
            current = null
            return context.stopService(Intent(context, CallForegroundService::class.java))
        }
    }

    private val notification by lazy { NChatCallNotification(this) }
    private var data = Bundle()
    private var avatar: Bitmap? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == NChatCallNotification.CONTROL) {
            val id = intent.getStringExtra("id")
            val command = intent.getStringExtra("command")
            if (id != null && id == owner && current === this && command != null) {
                onAction?.invoke(command, id)
            } else if (owner == null) {
                stopSelf(startId)
            }
            return START_NOT_STICKY
        }
        @Suppress("DEPRECATION")
        val callback = intent?.getParcelableExtra<ResultReceiver>("result")
        val next = intent?.getBundleExtra("state")
        if (next == null || owner == null || next.getString("id") != owner) {
            callback?.send(0, null)
            if (owner == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        if (promote(next)) {
            current = this
            callback?.send(1, null)
            if (!notification.enabled()) {
                onAction?.invoke("notificationsDisabled", requireNotNull(next.getString("id")))
            }
        } else {
            callback?.send(0, null)
            if (current == null) {
                owner = null
                stopSelf(startId)
            }
        }
        return START_NOT_STICKY
    }

    private fun promote(next: Bundle): Boolean {
        return try {
            if (current !== this) notification.createChannel(next.getString("channel").orEmpty())
            if (!next.getBoolean("showAvatar")) avatar = null
            val alert = notification.build(next, avatar)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                var type = 0
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                    if (next.getBoolean("camera")) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                }
                if (next.getBoolean("projection")) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                startForeground(NChatCallNotification.ID, alert, type)
            } else {
                startForeground(NChatCallNotification.ID, alert)
            }
            data = next
            true
        } catch (error: RuntimeException) {
            Log.w("NChatCall", "Cannot enter foreground: ${error.javaClass.simpleName}")
            false
        }
    }

    override fun onDestroy() {
        if (current === this) {
            current = null
            val id = owner
            owner = null
            if (id != null) onAction?.invoke("hangUp", id)
        }
        avatar = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
