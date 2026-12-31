package app.kumaanime

import android.app.Activity
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthInvalidUserException
import com.google.firebase.auth.FirebaseUser
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONException
import org.json.JSONObject

private const val DEFAULT = "default"
private const val EXPIRY_JOB = 44101
private const val REFRESH_JOB = 44102
private const val RESTART_JOB = 44103
private const val TAG = "NovaLauncher"
private const val LIFETIME = Long.MAX_VALUE
private class IconFailure(val code: String) : Exception(code)

// Keep alias/persistence operations ordered across Flutter engines, broadcasts and jobs.
// A slow token or ledger request must never hold up logout or a local expiry check.
private val stateWorker = Executors.newSingleThreadExecutor()
private val ledgerWorker = Executors.newSingleThreadExecutor()
private val main = Handler(Looper.getMainLooper())
private var launcher: LauncherState? = null

private fun submit(context: Context, work: LauncherState.() -> CompletableFuture<Any>): CompletableFuture<Any> =
    CompletableFuture.supplyAsync({
        val state = launcher ?: LauncherState(context).also { launcher = it }
        state.work()
    }, stateWorker).thenCompose { it }

// Android can finish a task whose root alias is disabled even with DONT_KILL_APP.
// Keep the alias outside the task that owns the Flutter engine and its navigation.
class LauncherEntry : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
            this@LauncherEntry.intent.extras?.let { putExtras(it) }
        })
        finish()
    }
}

class LauncherIconManager(context: Context, messenger: BinaryMessenger) {
    private val app = context.applicationContext
    private val channel = MethodChannel(messenger, "kumaanime.app/launcher_icon")
    @Volatile private var disposed = false
    private var applying = false

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            val uid = args?.get("uid") as? String
            val apply = call.method == "applyIcon"
            if (apply && applying) {
                result.error("busy", "An icon change is already in progress", null)
                return@setMethodCallHandler
            }
            val operation = when (call.method) {
                "getSelection" -> submit(app) { CompletableFuture.completedFuture(selection()) }
                "reconcileLocal" -> submit(app) { CompletableFuture.completedFuture(reconcileLocal(uid)) }
                "getAccess" -> submit(app) { refresh(cancelled = { disposed }) }
                "applyIcon" -> {
                    applying = true
                    submit(app) {
                        val id = args?.get("id") as? String ?: throw IconFailure("invalid_icon")
                        refresh(id, uid, cancelled = { disposed })
                    }
                }
                else -> return@setMethodCallHandler result.notImplemented()
            }
            operation.whenComplete { value, failure ->
                main.post {
                    if (apply) applying = false
                    if (disposed) return@post
                    if (failure == null) result.success(value) else {
                        val error = failure.cause ?: failure
                        if (error !is IconFailure) Log.e(TAG, "Launcher operation failed", error)
                        result.error((error as? IconFailure)?.code ?: "icon_change_failed", "Launcher operation failed", null)
                    }
                }
            }
        }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
    }
}

private class LauncherState(private val app: Context) {
    private val aliases = LauncherAliases(app)
    private val jobs = LauncherJobs(app)
    private val prefs = app.getSharedPreferences("nova_launcher", Context.MODE_PRIVATE)
    private val boot = Settings.Global.getInt(app.contentResolver, Settings.Global.BOOT_COUNT, -1)
    private var account = prefs.getString("account", null)
    private var session = 0L

    private fun member(): FirebaseUser? = try {
        FirebaseAuth.getInstance().currentUser?.takeUnless { it.isAnonymous }
    } catch (_: IllegalStateException) {
        // Optional builds without a configured Firebase app cannot grant Premium.
        null
    }

    private fun bind(uid: String?, logout: Boolean = false) {
        if (account == uid && !logout) return
        session++
        account = uid
        prefs.edit().clear().putString("account", uid).apply()
    }

    // The elapsed clock survives process death and clock edits. Only after a reboot
    // do we use the wall deadline reconstructed from the verified server duration.
    private fun deadline(): Long {
        val until = prefs.getLong("until", 0)
        if (until == 0L || until == LIFETIME) return until
        val now = System.currentTimeMillis()
        if (boot >= 0 && prefs.getInt("boot", -1) == boot) {
            return now + (prefs.getLong("elapsedUntil", 0) - SystemClock.elapsedRealtime())
        }
        return if (now < prefs.getLong("verifiedAt", 0)) 0L else until
    }

    private fun cache(access: LedgerResult) {
        if (access is LedgerResult.Granted) {
            val now = System.currentTimeMillis()
            val elapsed = access.elapsedUntil
            val until = if (elapsed == LIFETIME) LIFETIME else now + (elapsed - SystemClock.elapsedRealtime())
            prefs.edit().putLong("until", until).putLong("elapsedUntil", elapsed)
                .putLong("verifiedAt", now).putInt("boot", boot).apply()
        } else if (access == LedgerResult.Denied) {
            prefs.edit().remove("until").apply()
        }
    }

    fun selection(): String {
        val chosen = prefs.getString("icon", null)
        val enabled = aliases.enabled()
        // Unknown legacy owners, removed icons and interrupted multi-step changes
        // must not silently apply a different Premium design after an update.
        if (chosen != null && chosen in enabled && account != null) {
            if (enabled.size != 1) aliases.select(chosen, enabled)
            return chosen
        }
        if (enabled.singleOrNull() != DEFAULT) aliases.select(DEFAULT, enabled)
        if (chosen != null) prefs.edit().remove("icon").apply()
        return DEFAULT
    }

    private fun reset(restored: Boolean): String {
        aliases.select(DEFAULT)
        prefs.edit().remove("icon").putBoolean("restored", restored).apply()
        jobs.cancel()
        return DEFAULT
    }

    fun reconcileLocal(uid: String?): String {
        // A queued null is a logout even if the same account has already signed in again.
        bind(if (uid == null) null else member()?.uid, logout = uid == null)
        val icon = selection()
        if (icon == DEFAULT) {
            jobs.cancel()
            return DEFAULT
        }
        val until = deadline()
        if (until <= System.currentTimeMillis()) return reset(restored = true)
        jobs.watch(until)
        return icon
    }

    fun restart(): CompletableFuture<Any> {
        // Handle missed deadlines in the receiver. A second immediate service
        // start can time out while Android is cold-starting the Flutter engine.
        if (reconcileLocal(member()?.uid) != DEFAULT) jobs.restart()
        return CompletableFuture.completedFuture(Unit)
    }

    fun refresh(id: String? = null, uid: String? = null, job: Int? = null,
                cancelled: () -> Boolean): CompletableFuture<Any> {
        if (cancelled()) return CompletableFuture.completedFuture(Unit)
        if (id != null && !aliases.contains(id)) throw IconFailure("invalid_icon")
        val user = member()
        bind(user?.uid)
        if (id == DEFAULT) return CompletableFuture.completedFuture(reset(restored = false))
        val current = selection()
        if (current == DEFAULT) {
            jobs.cancel()
            if (job != null) return CompletableFuture.completedFuture(Unit)
        }
        if (job == null) jobs.cancelRestart()
        if (id != null && (user == null || user.uid != uid)) throw IconFailure("subscription_required")
        if (user == null) return CompletableFuture.completedFuture(status(0, unavailable = false))

        val ticket = session
        return CompletableFuture.supplyAsync({ Ledger.verify(user) }, ledgerWorker).thenApplyAsync({ access ->
            if (cancelled() || ticket != session) throw IconFailure("subscription_required")
            if (member()?.uid != user.uid) {
                reconcileLocal(member()?.uid)
                throw IconFailure("subscription_required")
            }
            cache(access)
            val until = deadline()
            val active = until > System.currentTimeMillis()
            val unavailable = access == LedgerResult.Invalid || (!active && access == LedgerResult.Offline)
            val selected = selection()
            if (!active && selected != DEFAULT) reset(restored = true)
            if (id != null) {
                if (unavailable) throw IconFailure("entitlement_unavailable")
                if (!active) throw IconFailure("subscription_required")
                aliases.select(id)
                prefs.edit().putString("icon", id).remove("restored").apply()
                if (member()?.uid != uid) {
                    reconcileLocal(member()?.uid)
                    throw IconFailure("subscription_required")
                }
                jobs.watch(until)
                id
            } else {
                if (active && selected != DEFAULT) jobs.watch(until, job)
                if (job == null) status(until, unavailable) else Unit
            }
        }, stateWorker)
    }

    private fun status(until: Long, unavailable: Boolean): Map<String, Any?> {
        val restored = prefs.getBoolean("restored", false)
        if (restored) prefs.edit().remove("restored").apply()
        val active = !unavailable && until > System.currentTimeMillis()
        return mapOf("active" to active, "expiresAt" to until.takeIf { active && it != LIFETIME },
            "restored" to restored, "unavailable" to unavailable)
    }
}

private class LauncherAliases(app: Context) {
    private val pm = app.packageManager
    private val components = mutableMapOf<String, ComponentName>()

    init {
        @Suppress("DEPRECATION")
        val info = pm.getPackageInfo(app.packageName, PackageManager.GET_ACTIVITIES or PackageManager.MATCH_DISABLED_COMPONENTS)
        for (alias in info.activities.orEmpty()) {
            if (alias.targetActivity != LauncherEntry::class.java.name) continue
            val id = if (alias.icon == R.mipmap.ic_launcher) DEFAULT else app.resources.getResourceEntryName(alias.icon)
            if (id != DEFAULT && !id.startsWith("nova_premium_")) throw IconFailure("unsupported")
            if (components.put(id, ComponentName(app, alias.name)) != null) throw IconFailure("unsupported")
        }
        if (DEFAULT !in components) throw IconFailure("unsupported")
    }

    fun contains(id: String) = id in components

    fun enabled(): List<String> = components.keys.filter { id ->
        when (pm.getComponentEnabledSetting(components.getValue(id))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> id == DEFAULT
            else -> false
        }
    }

    fun select(id: String, previous: List<String> = enabled()) {
        if (previous.singleOrNull() == id) return
        val changes = mutableMapOf<ComponentName, Int>()
        if (id !in previous) changes[components.getValue(id)] = PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        for (other in previous) if (other != id) changes[components.getValue(other)] = PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        val flags = PackageManager.DONT_KILL_APP
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.setComponentEnabledSettings(changes.map { (name, state) -> PackageManager.ComponentEnabledSetting(name, state, flags) })
        } else {
            // Enable the replacement first. MainActivity and its intent filters never change.
            try {
                changes.forEach { (name, state) -> pm.setComponentEnabledSetting(name, state, flags) }
            } catch (error: RuntimeException) {
                if (previous.size == 1 && id !in previous) {
                    pm.setComponentEnabledSetting(components.getValue(id), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, flags)
                }
                throw error
            }
        }
        if (enabled().singleOrNull() != id) throw IconFailure("icon_change_failed")
    }
}

private sealed interface LedgerResult {
    data class Granted(val elapsedUntil: Long) : LedgerResult
    data object Denied : LedgerResult
    data object Offline : LedgerResult
    data object Invalid : LedgerResult
}

private object Ledger {
    private class Denied : Exception()
    private val endpoint = if (BuildConfig.DEBUG && BuildConfig.NOVA_API_BASE_URL == "https://nova.invalid") {
        "http://127.0.0.1:38767"
    } else BuildConfig.NOVA_API_BASE_URL

    fun verify(user: FirebaseUser): LedgerResult {
        if (endpoint.isEmpty()) return LedgerResult.Invalid
        return try {
            val token = Tasks.await(user.getIdToken(false), 5, TimeUnit.SECONDS).token
            if (token.isNullOrBlank()) return LedgerResult.Invalid
            val sync = post("subscriptionSyncAccess", token)
            if (sync.opt("uid") != user.uid) return LedgerResult.Invalid
            if (sync.opt("active") == false) return LedgerResult.Denied
            if (sync.opt("active") != true) return LedgerResult.Invalid
            if (!sync.has("serverTimeMs") && !sync.has("activeUntil") && !sync.has("lifetime")) {
                // Older billing deployments did not include the validity window on sync.
                val state = post("subscriptionGetState", token)
                if (state.has("uid") && state.opt("uid") != user.uid) return LedgerResult.Invalid
                val entitlement = state.getJSONObject("entitlement")
                if (entitlement.has("uid") && entitlement.opt("uid") != user.uid) return LedgerResult.Invalid
                parse(state, entitlement)
            } else parse(sync, sync)
        } catch (_: Denied) {
            LedgerResult.Denied
        } catch (error: ExecutionException) {
            if (error.cause is FirebaseAuthInvalidUserException) LedgerResult.Denied else LedgerResult.Offline
        } catch (_: TimeoutException) {
            LedgerResult.Offline
        } catch (_: IOException) {
            LedgerResult.Offline
        } catch (_: JSONException) {
            LedgerResult.Invalid
        }
    }

    private fun parse(response: JSONObject, entitlement: JSONObject): LedgerResult {
        if (entitlement.opt("active") == false) return LedgerResult.Denied
        if (entitlement.opt("active") != true) return LedgerResult.Invalid
        val server = response.opt("serverTimeMs") as? Long ?: return LedgerResult.Invalid
        if (server <= 0L || !entitlement.has("activeUntil")) return LedgerResult.Invalid
        if (entitlement.opt("lifetime") == true && entitlement.isNull("activeUntil")) return LedgerResult.Granted(LIFETIME)
        if (entitlement.opt("lifetime") != false) return LedgerResult.Invalid
        val expiry = entitlement.opt("activeUntil") as? Long ?: return LedgerResult.Invalid
        if (expiry <= server) return LedgerResult.Denied
        if (expiry > 253402300799999L) return LedgerResult.Invalid
        return LedgerResult.Granted(SystemClock.elapsedRealtime() + (expiry - server))
    }

    private fun post(method: String, token: String): JSONObject {
        val connection = URL("$endpoint/$method").openConnection() as HttpURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.connectTimeout = 4000
            connection.readTimeout = 5000
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.outputStream.use { it.write("{}".toByteArray()) }
            when (connection.responseCode) {
                401, 403 -> throw Denied()
                200 -> return JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
                408, 429, in 500..599 -> throw IOException("Billing unavailable")
                else -> throw JSONException("Unexpected billing response")
            }
        } finally {
            connection.disconnect()
        }
    }
}

private class LauncherJobs(app: Context) {
    private val scheduler = app.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
    private val component = ComponentName(app, LauncherIconJob::class.java)

    private fun schedule(job: JobInfo) {
        if (scheduler.schedule(job) != JobScheduler.RESULT_SUCCESS) Log.w(TAG, "Job ${job.id} deferred by Android")
    }

    fun watch(until: Long, running: Int? = null) {
        if (scheduler.getPendingJob(REFRESH_JOB) == null) {
            schedule(JobInfo.Builder(REFRESH_JOB, component).setPersisted(true)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPeriodic(TimeUnit.HOURS.toMillis(6)).build())
        }
        val existing = scheduler.getPendingJob(EXPIRY_JOB)
        if (until == LIFETIME) {
            if (existing != null) scheduler.cancel(EXPIRY_JOB)
            return
        }
        // No connectivity constraint: a disconnected device still has to reset.
        if (running != EXPIRY_JOB && existing != null && kotlin.math.abs(existing.extras.getLong("until") - until) < 1000) return
        val delay = (until - System.currentTimeMillis()).coerceAtLeast(0)
        schedule(JobInfo.Builder(EXPIRY_JOB, component).setPersisted(true)
            .setExtras(PersistableBundle().apply { putLong("until", until) })
            .setMinimumLatency(delay).build())
    }

    fun restart() {
        schedule(JobInfo.Builder(RESTART_JOB, component)
            .setMinimumLatency(TimeUnit.MINUTES.toMillis(2))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).build())
    }

    fun cancelRestart() {
        if (scheduler.getPendingJob(RESTART_JOB) != null) scheduler.cancel(RESTART_JOB)
    }

    fun cancel() {
        for (id in EXPIRY_JOB..RESTART_JOB) if (scheduler.getPendingJob(id) != null) scheduler.cancel(id)
    }
}

class LauncherIconJob : JobService() {
    private val running = mutableMapOf<Int, AtomicBoolean>()

    override fun onStartJob(params: JobParameters): Boolean {
        val stopped = AtomicBoolean()
        running[params.jobId] = stopped
        submit(applicationContext) { refresh(job = params.jobId, cancelled = stopped::get) }.whenComplete { _, failure ->
            main.post {
                if (running[params.jobId] !== stopped) return@post
                running.remove(params.jobId)
                if (failure != null) Log.w(TAG, "Launcher reconciliation interrupted", failure)
                jobFinished(params, failure != null)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        running.remove(params.jobId)?.set(true)
        return true
    }
}

class LauncherIconReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED -> {
                val pending = goAsync()
                submit(context.applicationContext) { restart() }.whenComplete { _, failure ->
                    if (failure != null) Log.w(TAG, "Unable to resume launcher checks", failure)
                    pending.finish()
                }
            }
        }
    }
}
