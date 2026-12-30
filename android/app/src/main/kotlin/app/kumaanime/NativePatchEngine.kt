package app.kumaanime

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.StatFs
import android.os.SystemClock
import androidx.annotation.Keep
import java.io.File
import java.util.UUID

@Keep
internal object NativePatchEngine {
    init {
        System.loadLibrary("nova_patch")
    }

    external fun version(): Int
    external fun apply(source: String, patch: String, output: String, targetSize: Long): Boolean

    // JNI calls back synchronously on the serial update worker.
    fun interface Progress { fun report(bytes: Long): Boolean }
    var callback: Progress? = null

    @Keep
    fun progress(bytes: Long): Boolean = callback?.report(bytes) == true
}

internal class PatchTask(private val context: Context, private val files: NovaUpdateFiles) {
    @Volatile var cancelled = false

    fun checkActive() = verifyUpdate(!cancelled, "cancelled")

    fun apply(args: Map<*, *>, report: (Double) -> Unit) {
        checkActive()
        verifyUpdate(!files.playDistribution(), "incompatible")
        val part = args["part"] as String
        val source = args.artifact("source")
        val patch = args.artifact("patch")
        val target = args.artifact("target")
        val installed = files.installedParts()
        verifyUpdate(part in installed, "incompatible")
        val staging = files.staging
        val old = if (args["sourceInstalled"] as Boolean) installed.getValue(part) else staging.apk(source)
        val delta = File(staging.root, "partial/${patch.sha256}.part")
        val directory = staging.apkDir
        verifyUpdate(directory.canonicalFile == directory)
        verifyUpdate(directory.isDirectory || directory.mkdirs(), "storage")
        val buffer = ByteArray(128 * 1024)
        old.streamArtifact(buffer, source, checkActive = ::checkActive)
        delta.streamArtifact(buffer, patch, patchMagic, checkActive = ::checkActive)
        val free = StatFs(directory.path).availableBytes
        verifyUpdate(free >= target.size, "storage")
        val temp = File(directory, ".nova-patch-${UUID.randomUUID()}.tmp")
        val notification = if (args["notifications"] == true) PatchNotification(context) else null
        try {
            var lastProgress = 0L
            NativePatchEngine.callback = NativePatchEngine.Progress { bytes ->
                val now = SystemClock.elapsedRealtime()
                if (!cancelled && now - lastProgress >= 100) {
                    val fraction = bytes.coerceIn(0L, target.size).toDouble() / target.size
                    report(fraction)
                    notification?.show(fraction, now)
                    lastProgress = now
                }
                !cancelled
            }
            val rebuilt = try {
                NativePatchEngine.apply(old.path, delta.path, temp.path, target.size)
            } finally {
                NativePatchEngine.callback = null
            }
            checkActive()
            if (!rebuilt) {
                verifyUpdate(StatFs(directory.path).availableBytes >= target.size - temp.length(), "storage")
                throw UpdateError("verification")
            }
            temp.streamArtifact(buffer, target, checkActive = ::checkActive)
            checkActive()
            verifyUpdate(temp.renameTo(staging.apk(target)), "storage")
            report(1.0)
        } finally {
            temp.delete()
            notification?.dismiss()
        }
    }
}

@Suppress("DEPRECATION")
private class PatchNotification(private val context: Context) {
    private val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private val builder by lazy {
        val indonesian = context.resources.configuration.locales[0].language in listOf("id", "in")
        val title = if (indonesian) "Menerapkan patch Nova" else "Applying Nova patch"
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            val name = if (indonesian) "Pembaruan Nova" else "Nova updates"
            manager.createNotificationChannel(NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(context, CHANNEL)
        } else Notification.Builder(context).setPriority(Notification.PRIORITY_LOW)
        builder.setSmallIcon(R.drawable.ic_launcher_foreground).setContentTitle(title)
            .setOngoing(true).setOnlyAlertOnce(true).setCategory(Notification.CATEGORY_PROGRESS)
    }
    private var lastNotification = 0L
    private var shown = false

    fun show(fraction: Double, now: Long) {
        if (now - lastNotification < 500) return
        lastNotification = now
        try {
            if (manager.areNotificationsEnabled()) {
                manager.notify(ID, builder.setProgress(100, (fraction * 100).toInt(), false).build())
                shown = true
            }
        } catch (_: SecurityException) {
            // Notification permission can be revoked during reconstruction.
        }
    }

    fun dismiss() {
        if (shown) manager.cancel(ID)
    }

    companion object {
        private const val CHANNEL = "nova_patch"
        const val ID = 0x4e50
    }
}

/** Dart clears unfinished APKs on queue restore. A process death can also strand the notification. */
internal fun dismissStalePatchNotification(context: Context) {
    (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(PatchNotification.ID)
}
