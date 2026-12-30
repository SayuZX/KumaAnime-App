package app.kumaanime

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ResultReceiver

class LocationForegroundService : Service() {
    companion object {
        private const val STOP = "app.kumaanime.LOCATION_STOP"
        private const val CHANNEL = "nova_live_location"
        private const val NOTIFICATION = 9316
        var onStop: ((String) -> Unit)? = null
        var active: String? = null
            private set
    }

    private val handler = Handler(Looper.getMainLooper())
    private val manager by lazy { getSystemService(NOTIFICATION_SERVICE) as NotificationManager }
    private var deadline = 0L
    private val monitor = object : Runnable {
        override fun run() {
            val remaining = deadline - System.currentTimeMillis()
            if (remaining <= 0L || !allowed() || onStop == null) finish()
            else handler.postDelayed(this, minOf(remaining, 5000L))
        }
    }

    private fun allowed(): Boolean = manager.areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE) &&
        (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getStringExtra("id") ?: return START_NOT_STICKY
        if (intent.action == STOP) {
            if (active == id || active == null) finish()
            return START_NOT_STICKY
        }
        @Suppress("DEPRECATION")
        val result = intent.getParcelableExtra<ResultReceiver>("result")
        try {
            val notification = notification(intent, id)
            val until = intent.getLongExtra("until", 0L)
            check(onStop != null && active == null && allowed() && until > System.currentTimeMillis())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(NOTIFICATION, notification)
            }
            active = id
            deadline = until
            handler.post(monitor)
            result?.send(1, null)
        } catch (_: RuntimeException) {
            result?.send(0, null)
            if (active == null) stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun notification(args: Intent, id: String): Notification {
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(this, NOTIFICATION,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP), flags)
        val stop = PendingIntent.getService(this, NOTIFICATION,
            Intent(this, LocationForegroundService::class.java).apply {
                action = STOP
                data = Uri.fromParts("nova-location", id, null)
                putExtra("id", id)
            }, flags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL, args.getStringExtra("title").orEmpty(), NotificationManager.IMPORTANCE_LOW)
            channel.setShowBadge(false)
            channel.setSound(null, null)
            manager.createNotificationChannel(channel)
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.setContentTitle(args.getStringExtra("title"))
            .setContentText(args.getStringExtra("body"))
            .setContentIntent(open)
            .setDeleteIntent(stop)
            .setWhen(args.getLongExtra("until", 0L))
            .setUsesChronometer(true)
            .setChronometerCountDown(true)
            .setSmallIcon(R.drawable.ic_launcher_foreground)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .addAction(Notification.Action.Builder(null, args.getStringExtra("stop").orEmpty(), stop).build())
            .build()
    }

    private fun finish() {
        val id = active
        active = null
        if (id != null) onStop?.invoke(id)
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(monitor)
        val id = active
        active = null
        if (id != null) onStop?.invoke(id)
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
