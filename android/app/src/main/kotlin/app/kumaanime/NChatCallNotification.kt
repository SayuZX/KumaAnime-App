package app.kumaanime

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle

internal class NChatCallNotification(private val context: Context) {
    companion object {
        const val ID = 9314
        const val RESTORE = "app.kumaanime.CALL_RESTORE"
        const val CONTROL = "app.kumaanime.CALL_CONTROL"
        private const val CHANNEL = "kumaanime_call_fgs"
        private const val FLAGS = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    }

    private val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun enabled(): Boolean = manager.areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)

    fun createChannel(label: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, label, NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
                setSound(null, null)
            }
        )
    }

    private fun restore(id: String): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = RESTORE
            data = Uri.fromParts("nova-call", id, null)
            putExtra("id", id)
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        return PendingIntent.getActivity(context, ID, intent, FLAGS)
    }

    private fun control(id: String, command: String): PendingIntent {
        val intent = Intent(context, CallForegroundService::class.java).apply {
            action = CONTROL
            data = Uri.fromParts("nova-call", id, command)
            putExtra("id", id)
            putExtra("command", command)
        }
        return PendingIntent.getService(context, ID, intent, FLAGS)
    }

    fun update(state: Bundle, avatar: Bitmap?) {
        manager.notify(ID, build(state, avatar))
    }

    fun build(state: Bundle, avatar: Bitmap?): Notification {
        val lockScreen = buildVersion(state, null, null)
        return buildVersion(state, avatar, lockScreen)
    }

    private fun buildVersion(state: Bundle, avatar: Bitmap?, redacted: Notification?): Notification {
        val id = requireNotNull(state.getString("id"))
        val full = redacted != null
        val title = requireNotNull(state.getString(if (full) "title" else "publicTitle"))
        val connectedAt = state.getLong("connectedAt")
        val end = control(id, "hangUp")
        val video = state.getBoolean("video")
        val icon = if (video) R.drawable.ic_nchat_video else R.drawable.ic_nchat_call
        val status = state.getString("body").orEmpty()
        val mic = state.getString("mic").orEmpty()
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        }
        builder.setSmallIcon(icon)
            .setContentTitle(title)
            .setContentText(status)
            .setContentIntent(restore(id))
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(if (full) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(connectedAt > 0)
            .setUsesChronometer(connectedAt > 0)
        if (connectedAt > 0) builder.setWhen(connectedAt)
        if (redacted != null) builder.setPublicVersion(redacted)
        if (avatar != null) builder.setLargeIcon(avatar)
        fun action(label: String, command: String, drawable: Int) {
            builder.addAction(Notification.Action.Builder(
                Icon.createWithResource(context, drawable), label, control(id, command)
            ).build())
        }
        state.getString("muteLabel")?.let { label ->
            val muted = state.getBoolean("muted")
            if (!full && muted) return@let
            action(label, if (muted) "unmute" else "mute",
                if (muted) android.R.drawable.ic_btn_speak_now else android.R.drawable.ic_lock_silent_mode)
        }
        if (full) state.getString("output")?.let { output ->
            action(state.getString("outputLabel").orEmpty(), output,
                if (output == "speaker") android.R.drawable.ic_lock_silent_mode_off else R.drawable.ic_nchat_call)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val person = Person.Builder().setName(title).setImportant(true)
            if (avatar != null) person.setIcon(Icon.createWithBitmap(avatar))
            // CallStyle supplies its own body and mandatory hang-up action.
            builder.setSubText("$mic · $status")
                .setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
                .setStyle(Notification.CallStyle.forOngoingCall(person.build(), end).setIsVideo(video))
        } else {
            builder.setSubText(mic)
                .addAction(Notification.Action.Builder(
                    Icon.createWithResource(context, R.drawable.ic_nchat_call),
                    state.getString("end").orEmpty(), end
                ).build())
        }
        return builder.build()
    }
}
