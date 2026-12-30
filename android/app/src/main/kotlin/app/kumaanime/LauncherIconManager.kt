package app.kumaanime

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.google.firebase.auth.FirebaseAuth
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import org.json.JSONException
import org.json.JSONObject
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Launcher selection is device-local; it never changes the user's profile or cosmetics. */
class LauncherIconManager(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "kumaanime.app/launcher_icon")
    private val handler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var disposed = false
    private var applying = false
    private val aliases = linkedMapOf(
        "default" to "LauncherDefault",
        "sakura" to "LauncherSakura",
        "amber" to "LauncherAmber",
        "mint" to "LauncherMint",
        "midnight" to "LauncherMidnight",
        "frost" to "LauncherFrost"
    )

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getSelection" -> result.success(selection())
                "getAccess" -> checkSubscription { allowed, error ->
                    if (error != null) result.error("entitlement_unavailable", error, null)
                    else result.success(allowed)
                }
                "applyIcon" -> {
                    val id = call.argument<String>("id")
                    when {
                        id == null || !aliases.containsKey(id) ->
                            result.error("invalid_icon", "Unknown launcher icon", null)
                        applying -> result.error("busy", "An icon change is already in progress", null)
                        id == "default" -> apply(id, result)
                        else -> {
                            applying = true
                            checkSubscription { allowed, error ->
                                applying = false
                                when {
                                    error != null -> result.error("entitlement_unavailable", error, null)
                                    !allowed -> result.error("subscription_required", "An active subscription is required", null)
                                    else -> apply(id, result)
                                }
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun component(alias: String) =
        ComponentName(context, "app.kumaanime.$alias")

    private fun selection(): String {
        val pm = context.packageManager
        return aliases.entries.firstOrNull { (id, alias) ->
            when (pm.getComponentEnabledSetting(component(alias))) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> id == "default"
                else -> false
            }
        }?.key ?: "default"
    }

    private fun checkSubscription(done: (Boolean, String?) -> Unit) {
        val user = FirebaseAuth.getInstance().currentUser
        if (user == null || user.isAnonymous) {
            done(false, null)
            return
        }
        val uid = user.uid
        var settled = false
        val timeout = Runnable {
            if (!settled && !disposed) {
                settled = true
                done(false, "Could not verify the subscription. Try again when online.")
            }
        }
        handler.postDelayed(timeout, 15000)
        user.getIdToken(false).addOnCompleteListener { task ->
            if (settled || disposed) return@addOnCompleteListener
            val token = if (task.isSuccessful) task.result?.token else null
            if (token.isNullOrBlank()) {
                settled = true
                handler.removeCallbacks(timeout)
                done(false, "Sign in again to verify your subscription.")
                return@addOnCompleteListener
            }
            worker.execute {
                val active = try {
                    verifiedAccess(uid, token)
                } catch (_: IOException) {
                    null
                } catch (_: JSONException) {
                    null
                }
                handler.post {
                    if (settled || disposed) return@post
                    settled = true
                    handler.removeCallbacks(timeout)
                    val current = FirebaseAuth.getInstance().currentUser
                    when {
                        current == null || current.isAnonymous || current.uid != uid -> done(false, null)
                        active == null -> done(false, "Subscription verification unavailable.")
                        else -> done(active, null)
                    }
                }
            }
        }
    }

    // The billing archive cannot serve user profiles. Ask the same authoritative
    // ledger as checkout without accepting an endpoint or access flag from Dart.
    private fun verifiedAccess(uid: String, token: String): Boolean? {
        val base = BuildConfig.NOVA_API_BASE_URL
        if (base.isEmpty()) return null
        val endpoint = if (BuildConfig.DEBUG && base == "https://nova.invalid") {
            "http://127.0.0.1:38767"
        } else base
        val connection = URL("$endpoint/subscriptionSyncAccess").openConnection() as HttpURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 5000
            connection.readTimeout = 7000
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.outputStream.use { it.write("{}".toByteArray()) }
            if (connection.responseCode != 200) return null
            val data = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
            if (data.opt("uid") != uid) return null
            return data.opt("active") as? Boolean
        } finally {
            connection.disconnect()
        }
    }

    private fun apply(id: String, result: MethodChannel.Result) {
        val pm = context.packageManager
        val selected = component(aliases.getValue(id))
        val components = aliases.values.map(::component)
        val original = components.associateWith(pm::getComponentEnabledSetting)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.setComponentEnabledSettings(components.map { name ->
                    PackageManager.ComponentEnabledSetting(
                        name,
                        if (name == selected) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP
                    )
                })
            } else {
                // Enable the replacement first. MainActivity itself is never disabled.
                pm.setComponentEnabledSetting(selected, PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
                components.filter { it != selected }.forEach { name ->
                    pm.setComponentEnabledSetting(name, PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
                }
            }
            // PackageManager persists the alias selection across app and device restarts.
            result.success(selection())
        } catch (_: Exception) {
            // Restore the launcher state if any legacy multi-step change fails.
            original.entries.sortedBy { (_, state) ->
                if (state == PackageManager.COMPONENT_ENABLED_STATE_DISABLED) 1 else 0
            }.forEach { (name, state) ->
                runCatching { pm.setComponentEnabledSetting(name, state, PackageManager.DONT_KILL_APP) }
            }
            result.error("icon_change_failed", "The launcher icon could not be changed", null)
        }
    }

    fun dispose() {
        disposed = true
        worker.shutdownNow()
        handler.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
    }
}
