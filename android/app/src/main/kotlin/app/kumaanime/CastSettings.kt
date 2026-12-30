package app.kumaanime

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings

internal fun openCastSettings(activity: Activity): Boolean = try {
    activity.startActivity(Intent(Settings.ACTION_CAST_SETTINGS))
    true
} catch (_: ActivityNotFoundException) {
    false
} catch (_: SecurityException) {
    false
}
