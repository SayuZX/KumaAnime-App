package app.kumaanime

import android.app.Activity
import android.os.StatFs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

// A single worker also serializes JNI and process recovery across activity recreation.
internal val updateWorker = Executors.newSingleThreadExecutor()

internal class NovaUpdateChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "kumaanime.app/nova_updates")
    private val context = activity.applicationContext
    private val files = NovaUpdateFiles(context)
    private var patch: PatchTask? = null
    private var installer: NovaPackageInstaller? = null
    @Volatile private var disposed = false

    init {
        updateWorker.execute { dismissStalePatchNotification(context) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "availableStorage" -> result.success(StatFs(context.filesDir.path).availableBytes)
                "platformInfo" -> background(result, "incompatible") { files.platformInfo() }
                "readInstalled" -> background(result, "incompatible") {
                    files.readInstalled { verifyUpdate(!disposed, "cancelled") }
                }
                "applyPatch" -> {
                    if (patch != null || NovaInstallReceiver.pending != null) {
                        result.error("incompatible", "An update is already active.", null)
                        return@setMethodCallHandler
                    }
                    val task = PatchTask(context, files)
                    patch = task
                    background(result, "verification", task) {
                        task.apply(call.arguments as Map<*, *>) { fraction ->
                            activity.runOnUiThread {
                                if (patch === task && !task.cancelled) channel.invokeMethod("patchProgress", fraction)
                            }
                        }
                        null
                    }
                }
                "cancelPatch" -> {
                    patch?.cancelled = true
                    result.success(null)
                }
                "installApk" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null || patch != null || NovaInstallReceiver.pending != null) {
                        result.error("install", "APK installation is not allowed.", null)
                        return@setMethodCallHandler
                    }
                    val request = NovaPackageInstaller(activity, files, args) { error ->
                        installer = null
                        if (error == null) result.success(null) else result.error(error, "Installation failed.", null)
                    }
                    installer = request
                    NovaInstallReceiver.pending = request
                    request.start(allowSettings = true)
                }
                "installResult" -> result.success(NovaInstallReceiver.consume(context, files))
                else -> result.notImplemented()
            }
        }
    }

    private fun background(
        result: MethodChannel.Result,
        failureCode: String,
        task: PatchTask? = null,
        action: () -> Any?,
    ) {
        updateWorker.execute {
            var code: String? = null
            val value = try {
                action()
            } catch (failure: Exception) {
                code = (failure as? UpdateError)?.code ?: failureCode
                null
            } catch (_: LinkageError) {
                code = "incompatible"
                null
            }
            activity.runOnUiThread {
                if (disposed) return@runOnUiThread
                if (task != null) patch = null
                val error = code
                if (error == null) result.success(value) else result.error(error, "Nova update failed.", null)
            }
        }
    }

    fun onActivityResult(requestCode: Int): Boolean {
        if (requestCode != NovaPackageInstaller.REQUEST_INSTALL_PERMISSION) return false
        installer?.start(allowSettings = false)
        return true
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        patch?.cancelled = true
        installer?.dispose()
    }
}
