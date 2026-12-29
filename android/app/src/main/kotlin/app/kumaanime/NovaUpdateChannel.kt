package app.kumaanime

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Process
import android.os.StatFs
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class NovaApkProvider : FileProvider()

@Suppress("DEPRECATION")
internal class NovaUpdateChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "kumaanime.app/nova_updates")
    private val worker = Executors.newSingleThreadExecutor()
    private val packages = activity.packageManager
    private val packageName = activity.packageName
    private val apk = File(activity.filesDir, "nova-updates/apk/nova.apk")
    private var pending: MethodChannel.Result? = null
    private var expectedBuild = 0L

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "availableStorage" -> result.success(StatFs(activity.filesDir.path).availableBytes)
                "platformInfo" -> {
                    val abis = if (Process.is64Bit()) Build.SUPPORTED_64_BIT_ABIS else Build.SUPPORTED_32_BIT_ABIS
                    result.success(mapOf(
                        "architecture" to (abis.firstOrNull() ?: "universal"),
                        "distribution" to if (playDistribution()) "play" else "apk",
                        "buildNumber" to packages.getPackageInfo(packageName, 0).code().toString(),
                        "packageName" to packageName,
                    ))
                }
                "installApk" -> {
                    val build = call.argument<String>("build")?.toLongOrNull()
                    val path = call.argument<String>("path")
                    if (pending != null || build == null || path != apk.path || playDistribution()) {
                        result.error("install", "APK installation is not allowed.", null)
                    } else {
                        pending = result
                        expectedBuild = build
                        verifyAndLaunch(allowSettings = true)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun playDistribution(): Boolean {
        if (BuildConfig.NOVA_PLAY) return true
        return if (Build.VERSION.SDK_INT >= 30) {
            val source = packages.getInstallSourceInfo(packageName)
            source.installingPackageName == PLAY || source.initiatingPackageName == PLAY ||
                (Build.VERSION.SDK_INT >= 34 && source.updateOwnerPackageName == PLAY)
        } else {
            packages.getInstallerPackageName(packageName) == PLAY
        }
    }

    private fun PackageInfo.code(): Long =
        if (Build.VERSION.SDK_INT >= 28) longVersionCode else versionCode.toLong()

    private fun PackageInfo.signers(): Set<Signature> =
        if (Build.VERSION.SDK_INT >= 28) signingInfo?.apkContentsSigners?.toSet().orEmpty()
        else signatures?.toSet().orEmpty()

    private fun verify(build: Long) {
        check(!playDistribution() && apk.isFile && apk.canonicalFile == apk)
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
                    else PackageManager.GET_SIGNATURES
        val candidate = checkNotNull(packages.getPackageArchiveInfo(apk.path, flags))
        val installed = packages.getPackageInfo(packageName, flags)
        check(candidate.packageName == packageName && candidate.code() == build && build > installed.code())
        val expected = installed.signers()
        check(expected.isNotEmpty() && expected == candidate.signers())
    }

    private fun verifyAndLaunch(allowSettings: Boolean) {
        val result = pending ?: return
        val build = expectedBuild
        worker.execute {
            val failure = try {
                verify(build)
                null
            } catch (error: Exception) {
                error
            }
            activity.runOnUiThread {
                if (pending !== result) return@runOnUiThread
                if (failure != null || activity.isFinishing || activity.isDestroyed) {
                    fail("APK validation failed.")
                    return@runOnUiThread
                }
                try {
                    if (Build.VERSION.SDK_INT >= 26 && !packages.canRequestPackageInstalls()) {
                        if (!allowSettings) {
                            fail("Installation permission denied.")
                            return@runOnUiThread
                        }
                        activity.startActivityForResult(
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")),
                            REQUEST_INSTALL_PERMISSION,
                        )
                        return@runOnUiThread
                    }
                    val uri = FileProvider.getUriForFile(activity, "$packageName.nova.updates", apk)
                    val intent = Intent(Intent.ACTION_INSTALL_PACKAGE)
                        .setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    val installer = packages.resolveActivity(
                        intent, PackageManager.MATCH_SYSTEM_ONLY or PackageManager.MATCH_DEFAULT_ONLY,
                    ) ?: error("No system installer")
                    intent.setClassName(installer.activityInfo.packageName, installer.activityInfo.name)
                    activity.startActivity(intent)
                    pending = null
                    result.success(null)
                } catch (error: RuntimeException) {
                    fail("Unable to launch the system installer.")
                }
            }
        }
    }

    fun onActivityResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_INSTALL_PERMISSION) return false
        verifyAndLaunch(allowSettings = false)
        return true
    }

    private fun fail(message: String) {
        pending?.error("install", message, null)
        pending = null
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        fail("Installation interrupted.")
        worker.shutdown()
    }

    private companion object {
        const val PLAY = "com.android.vending"
        const val REQUEST_INSTALL_PERMISSION = 0x4e55
    }
}
