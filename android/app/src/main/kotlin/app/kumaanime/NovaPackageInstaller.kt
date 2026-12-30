package app.kumaanime

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.StatFs
import android.provider.Settings
import android.system.ErrnoException
import android.system.OsConstants
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import org.xmlpull.v1.XmlPullParser
import java.io.File

private const val SESSION = "session"
private const val BUILD = "build"
private const val VERSION = "version"
private const val SIGNER = "signer"
private const val RESULT = "result"
private val Context.installState get() = getSharedPreferences("nova_apk_install", Context.MODE_PRIVATE)

private fun Context.storeResult(error: String?) {
    val edit = installState.edit().clear()
    if (error != null) edit.putString(RESULT, error)
    edit.apply()
}

internal data class InstalledRelease(val build: Long, val version: String?, val signer: String?) {
    fun matches(expected: InstalledRelease): Boolean {
        if (build <= 0 || build != expected.build || version.isNullOrBlank() || signer.isNullOrBlank()) return false
        // Existing v1 PackageInstaller sessions only persisted the expected versionCode.
        return (expected.version == null && expected.signer == null) || this == expected
    }
}

private fun Context.verifyInstalled(files: NovaUpdateFiles): Boolean {
    val state = installState
    val expected = InstalledRelease(state.getLong(BUILD, -1), state.getString(VERSION, null), state.getString(SIGNER, null))
    val installed = files.installed()
    return installed.packageName == files.packageName &&
        InstalledRelease(installed.code(), installed.versionName, installed.signerDigest()).matches(expected)
}

internal fun installError(status: Int): String? = when (status) {
    PackageInstaller.STATUS_SUCCESS -> null
    PackageInstaller.STATUS_FAILURE_ABORTED -> "cancelled"
    PackageInstaller.STATUS_FAILURE_STORAGE -> "storage"
    PackageInstaller.STATUS_FAILURE_BLOCKED -> "installBlocked"
    PackageInstaller.STATUS_FAILURE_CONFLICT -> "installConflict"
    PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "installIncompatible"
    PackageInstaller.STATUS_FAILURE_INVALID -> "installInvalid"
    else -> "install"
}

/** Explicit, non-exported receiver: Android may deliver the final status in a new process. */
class NovaInstallReceiver : BroadcastReceiver() {
    @Suppress("DEPRECATION")
    override fun onReceive(context: Context, intent: Intent) {
        val session = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
        val state = context.installState
        if (session < 0 || session != state.getInt(SESSION, -1)) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val request = pending
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val prompt = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            if (prompt != null && request?.confirm(prompt) == true) return
            // Never start an installation UI from an unattended background receiver.
            abandon(context, session)
        }
        val error = if (status == PackageInstaller.STATUS_SUCCESS && !context.verifyInstalled(NovaUpdateFiles(context))) {
            "installInvalid"
        } else installError(status)
        if (request != null) request.finish(error) else context.storeResult(error)
    }

    internal companion object {
        var pending: NovaPackageInstaller? = null

        fun abandon(context: Context, session: Int) {
            try {
                context.packageManager.packageInstaller.abandonSession(session)
            } catch (_: SecurityException) {
                // The platform already removed the session or took ownership during commit.
            } catch (_: IllegalStateException) {
                // A finalized session cannot be abandoned.
            }
        }

        fun consume(context: Context, files: NovaUpdateFiles): String? {
            if (pending != null) return null
            val state = context.installState
            val session = state.getInt(SESSION, -1)
            val error = if (session >= 0) {
                if (context.verifyInstalled(files)) null else {
                    abandon(context, session)
                    "install"
                }
            } else state.getString(RESULT, null)
            if (session >= 0 || error != null) state.edit().clear().apply()
            return error
        }
    }
}

internal class NovaPackageInstaller(
    private val activity: Activity,
    private val files: NovaUpdateFiles,
    private val args: Map<*, *>,
    private val done: (String?) -> Unit,
) {
    private val context = activity.applicationContext
    private val installer = files.packages.packageInstaller
    private val state = context.installState
    @Volatile private var disposed = false

    fun start(allowSettings: Boolean) {
        updateWorker.execute {
            try {
                verifyUpdate(!files.playDistribution(), "installBlocked")
                stage((args["build"] as String).toLong(), allowSettings)
            } catch (failure: Exception) {
                val code = when {
                    failure is UpdateError -> failure.code
                    failure is SecurityException -> "installBlocked"
                    (failure.cause as? ErrnoException)?.errno == OsConstants.ENOSPC -> "storage"
                    else -> "install"
                }
                activity.runOnUiThread { finish(code) }
            }
        }
    }

    private fun requestPermission() {
        if (disposed) return
        try {
            val settings = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${files.packageName}"))
            activity.startActivityForResult(settings, REQUEST_INSTALL_PERMISSION)
        } catch (_: RuntimeException) {
            finish("installPermission")
        }
    }

    private fun stage(build: Long, allowSettings: Boolean) {
        val installed = files.installed()
        verifyUpdate(build > installed.code(), "incompatible")
        val version = args["version"] as String
        val parts = (args["parts"] as List<*>).map { row ->
            row as Map<*, *>
            (row["name"] as String) to row.artifact()
        }
        verifyUpdate(version.isNotBlank() && parts.map { it.first } == files.installedParts(installed).keys.toList(), "incompatible")
        val staging = files.staging
        val base = staging.checkedBase(args["path"])
        val size = parts.fold(0L) { bytes, (_, artifact) -> Math.addExact(bytes, artifact.size) }
        verifyUpdate(StatFs(staging.apkDir.path).availableBytes >= size, "storage")
        val cluster = parts.size > 1 && Build.VERSION.SDK_INT >= 30
        val archive = if (cluster) staging.apkDir else base
        val candidate = files.packages.getPackageArchiveInfo(archive.path, files.signingFlags)
            ?: throw UpdateError("verification")
        verifyUpdate(candidate.packageName == files.packageName && candidate.code() == build)
        verifyUpdate(candidate.versionName == version)
        if (cluster) verifyUpdate(candidate.splitNames.orEmpty().sorted() == parts.drop(1).map { it.first })
        val signer = installed.signerDigest() ?: throw UpdateError("installConflict")
        verifyUpdate(candidate.signerDigest() == signer, "installConflict")
        if (Build.VERSION.SDK_INT >= 26 && !files.packages.canRequestPackageInstalls()) {
            verifyUpdate(allowSettings, "installPermission")
            activity.runOnUiThread { requestPermission() }
            return
        }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(files.packageName)
            setSize(size)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        verifyUpdate(!disposed, "cancelled")
        val id = installer.createSession(params)
        try {
            verifyUpdate(state.edit().clear().putInt(SESSION, id).putLong(BUILD, build)
                .putString(VERSION, version).putString(SIGNER, signer).commit(), "storage")
            installer.openSession(id).use { session ->
                val buffer = ByteArray(128 * 1024)
                parts.forEachIndexed { index, (name, expected) ->
                    val file = if (index == 0) base else staging.apk(expected)
                    val entry = if (index == 0) "base.apk" else "split_$index.apk"
                    session.openWrite(entry, 0, expected.size).use { output ->
                        file.streamArtifact(buffer, expected, output = output) { verifyUpdate(!disposed, "cancelled") }
                        session.fsync(output)
                    }
                    if (index > 0 && !cluster) verifySplit(file, name, build)
                }
                verifyUpdate(!disposed, "cancelled")
                verifyUpdate(!files.playDistribution(), "installBlocked")
                // The installer fills in EXTRA_STATUS and EXTRA_INTENT; immutable senders drop both.
                val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
                val callback = PendingIntent.getBroadcast(context, id, Intent(context, NovaInstallReceiver::class.java), flags)
                session.commit(callback.intentSender)
            }
        } catch (failure: Exception) {
            NovaInstallReceiver.abandon(context, id)
            throw failure
        }
    }

    // Android 7–10 only parses monolithic archives. Read the split metadata and
    // let PackageInstaller enforce all split certificates atomically on those releases.
    private fun verifySplit(file: File, name: String, build: Long) {
        val app = ApplicationInfo().apply {
            packageName = files.packageName
            sourceDir = file.path
            publicSourceDir = file.path
        }
        val assets = files.packages.getResourcesForApplication(app).assets
        assets.openXmlResourceParser("AndroidManifest.xml").use { xml ->
            var event = xml.next()
            while (event != XmlPullParser.START_TAG && event != XmlPullParser.END_DOCUMENT) event = xml.next()
            verifyUpdate(event == XmlPullParser.START_TAG && xml.name == "manifest")
            verifyUpdate(xml.getAttributeValue(null, "package") == files.packageName && xml.getAttributeValue(null, "split") == name)
            val android = "http://schemas.android.com/apk/res/android"
            val code = xml.getAttributeIntValue(android, "versionCode", -1)
            val major = xml.getAttributeIntValue(android, "versionCodeMajor", 0)
            verifyUpdate(code.toLong() == build && major == 0)
        }
    }

    fun confirm(prompt: Intent): Boolean {
        if (disposed || activity.isFinishing || activity.isDestroyed) return false
        if (activity is LifecycleOwner && !activity.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) return false
        return try {
            activity.startActivity(prompt)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    fun finish(error: String?) {
        if (NovaInstallReceiver.pending !== this) return
        NovaInstallReceiver.pending = null
        // The live method channel consumes this result; only a cold receiver must persist it.
        context.storeResult(null)
        done(error)
    }

    fun dispose() {
        disposed = true
        if (NovaInstallReceiver.pending === this) NovaInstallReceiver.pending = null
    }

    companion object {
        const val REQUEST_INSTALL_PERMISSION = 0x4e55
    }
}
