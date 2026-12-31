package app.kumaanime

import android.app.KeyguardManager
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.graphics.Color
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.util.Rational
import android.view.View
import android.view.WindowManager
import androidx.annotation.NonNull
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import app.kumaanime.spatial.SpatialChannel
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File


class MainActivity : AudioServiceFragmentActivity() {
    // The system can destroy an Activity without terminating the app process.
    // A fresh Flutter engine in that process must not replay the opening.
    private companion object {
        var hasDisplayedFrame = false
    }

    override fun getDartEntrypointArgs(): List<String>? {
        val args = super.getDartEntrypointArgs()
        return if (hasDisplayedFrame) args.orEmpty() + "--nova-warm" else args
    }

    private val frameListener = object : FlutterUiDisplayListener {
        override fun onFlutterUiDisplayed() { hasDisplayedFrame = true }
        override fun onFlutterUiNoLongerDisplayed() = Unit
    }
    private var calls: MethodChannel? = null
    private var privacy: MethodChannel? = null
    private var callPip = false
    private var inCallPip = false
    private val secureWindow: Boolean
        get() = (window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE) != 0

    private lateinit var channel: MethodChannel
    private var novaWorldWindowChannel: MethodChannel? = null
    private var novaWorld: NovaWorldChannel? = null
    private var audioFxManager: AudioFxManager? = null
    private var spatial: SpatialChannel? = null
    private var voiceNoteAudio: VoiceNoteAudioChannel? = null
    private var readerBridge: NovaReaderBridge? = null
    private var launcherIconManager: LauncherIconManager? = null
    private var updates: NovaUpdateChannel? = null
    private var tampered: Boolean = false
    private var ringtonePlayer: MediaPlayer? = null
    private var ringbackTone: ToneGenerator? = null
    private var vibrator: Vibrator? = null

    private fun deviceVibrator(): Vibrator? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(VIBRATOR_SERVICE) as? Vibrator
        }
    }

    private var pipAutoEnter = false

    private fun updatePipAutoEnter(enabled: Boolean, numerator: Int = 16, denominator: Int = 9) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return
        pipAutoEnter = enabled
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val num = if (numerator > 0) numerator else 16
                val den = if (denominator > 0) denominator else 9
                val aspect = Rational(num, den)
                val builder = PictureInPictureParams.Builder()
                    .setAutoEnterEnabled(enabled)
                if (aspect.toFloat() in 0.4184f..2.39f) {
                    builder.setAspectRatio(aspect)
                }
                setPictureInPictureParams(builder.build())
            } catch (_: Exception) {}
        }
    }

    private fun startRingtone(sound: Boolean, vibration: Boolean, tone: String?, pattern: String?) {
        stopCallSounds()
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        val uri = RingtoneManager.getDefaultUri(if (tone == "alarm") RingtoneManager.TYPE_ALARM else RingtoneManager.TYPE_RINGTONE)
        if (sound && uri != null && audio.ringerMode == AudioManager.RINGER_MODE_NORMAL) try {
            val player = MediaPlayer()
            ringtonePlayer = player
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            player.setDataSource(this, uri)
            player.isLooping = true
            player.setOnPreparedListener { if (ringtonePlayer === it) it.start() }
            player.prepareAsync()
        } catch (_: Exception) {
            ringtonePlayer?.release()
            ringtonePlayer = null
        }
        if (!vibration || audio.ringerMode == AudioManager.RINGER_MODE_SILENT) return
        try {
            val vib = deviceVibrator() ?: return
            vibrator = vib
            val waveform = when (pattern) {
                "short" -> longArrayOf(0, 90, 1500)
                "double" -> longArrayOf(0, 120, 100, 120, 1500)
                else -> longArrayOf(0, 900, 700, 900, 700)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib.vibrate(VibrationEffect.createWaveform(waveform, 0))
            } else {
                @Suppress("DEPRECATION")
                vib.vibrate(waveform, 0)
            }
        } catch (_: Exception) {
        }
    }

    private fun startRingback() {
        stopCallSounds()
        try {
            ringbackTone = ToneGenerator(AudioManager.STREAM_VOICE_CALL, 65).apply {
                startTone(ToneGenerator.TONE_SUP_RINGTONE)
            }
        } catch (_: Exception) {
        }
    }

    private fun stopCallSounds() {
        try {
            ringtonePlayer?.release()
        } catch (_: Exception) {
        }
        ringtonePlayer = null
        try {
            ringbackTone?.stopTone()
            ringbackTone?.release()
        } catch (_: Exception) {
        }
        ringbackTone = null
        try {
            vibrator?.cancel()
        } catch (_: Exception) {
        }
        vibrator = null
    }

    private var isImmersive = false

    private fun enableEdgeToEdge() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
    }

    private fun hideSystemBars() {
        val controller = WindowInsetsControllerCompat(window, window.decorView)
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
        isImmersive = true
    }

    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean =
        readerBridge?.dispatch(event) == true || super.dispatchKeyEvent(event)

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && isImmersive) hideSystemBars()
    }

    private fun flutterOrientations(policy: Int): List<String> = when (policy) {
        ActivityInfo.SCREEN_ORIENTATION_PORTRAIT -> listOf("portraitUp")
        ActivityInfo.SCREEN_ORIENTATION_REVERSE_PORTRAIT -> listOf("portraitDown")
        ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE -> listOf("landscapeLeft")
        ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE -> listOf("landscapeRight")
        ActivityInfo.SCREEN_ORIENTATION_USER_PORTRAIT,
        ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT -> listOf("portraitUp", "portraitDown")
        ActivityInfo.SCREEN_ORIENTATION_USER_LANDSCAPE,
        ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE -> listOf("landscapeLeft", "landscapeRight")
        ActivityInfo.SCREEN_ORIENTATION_USER,
        ActivityInfo.SCREEN_ORIENTATION_SENSOR -> listOf("portraitUp", "landscapeLeft", "landscapeRight")
        ActivityInfo.SCREEN_ORIENTATION_FULL_USER,
        ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR -> listOf("portraitUp", "landscapeLeft", "portraitDown", "landscapeRight")
        else -> emptyList()
    }

    @Suppress("DEPRECATION")
    private fun captureNovaWorldWindow(): Map<String, Any> {
        val orientation = requestedOrientation
        val orientations = flutterOrientations(orientation)
        // SystemChrome maps sensor policies to USER variants, which honor rotation lock.
        val useRawOrientation = when (orientation) {
            ActivityInfo.SCREEN_ORIENTATION_SENSOR,
            ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR,
            ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT,
            ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE -> true
            else -> orientations.isEmpty() && orientation != ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
        val decor = window.decorView
        val flags = decor.systemUiVisibility
        val insets = ViewCompat.getRootWindowInsets(decor)
        val top = insets?.isVisible(WindowInsetsCompat.Type.statusBars())
            ?: (flags and View.SYSTEM_UI_FLAG_FULLSCREEN == 0)
        val bottom = insets?.isVisible(WindowInsetsCompat.Type.navigationBars())
            ?: (flags and View.SYSTEM_UI_FLAG_HIDE_NAVIGATION == 0)
        val cutout = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode
        } else 0
        return mapOf(
            "orientations" to orientations,
            "useRawOrientation" to useRawOrientation,
            "immersive" to (isImmersive || (!top && !bottom)),
            "top" to top,
            "bottom" to bottom,
            "sdkInt" to Build.VERSION.SDK_INT,
            "requestedOrientation" to orientation,
            "layoutInDisplayCutoutMode" to cutout,
            "systemBarsBehavior" to WindowInsetsControllerCompat(window, decor).systemBarsBehavior,
            "systemUiVisibility" to flags,
            "isImmersive" to isImmersive
        )
    }

    private fun setNovaWorldCutout(mode: Int) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        val attributes = window.attributes
        if (attributes.layoutInDisplayCutoutMode == mode) return
        attributes.layoutInDisplayCutoutMode = mode
        window.attributes = attributes
    }

    @Suppress("DEPRECATION")
    private fun restoreNovaWorldWindow(snapshot: Map<String, Any>) {
        isImmersive = snapshot.getValue("isImmersive") as Boolean
        val orientation = snapshot.getValue("requestedOrientation") as Int
        if (requestedOrientation != orientation) requestedOrientation = orientation
        setNovaWorldCutout(snapshot.getValue("layoutInDisplayCutoutMode") as Int)
        val decor = window.decorView
        val controller = WindowInsetsControllerCompat(window, decor)
        controller.systemBarsBehavior = snapshot.getValue("systemBarsBehavior") as Int
        // Flutter writes legacy layout and visibility flags even on modern Android.
        decor.systemUiVisibility = snapshot.getValue("systemUiVisibility") as Int
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val status = WindowInsetsCompat.Type.statusBars()
            val navigation = WindowInsetsCompat.Type.navigationBars()
            if (snapshot.getValue("top") as Boolean) controller.show(status) else controller.hide(status)
            if (snapshot.getValue("bottom") as Boolean) controller.show(navigation) else controller.hide(navigation)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Early anti-tamper / anti-frida before FlutterEngine loads native libs
        if (BuildConfig.DEBUG.not()) {
            tampered = detectTamperEarly()
        }
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Flutter continues the same mark on its first frame.
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
        enableEdgeToEdge()
        if (tampered) {
            finishAffinity()
            System.exit(0)
            return
        }
    }

    override fun onPostResume() {
        super.onPostResume()
        enableEdgeToEdge()
    }

    private fun detectTamperEarly(): Boolean {
        // Frida / Xposed / Magisk maps scan — cheap, synchronous
        return try {
            val maps = File("/proc/self/maps").readText()
            maps.contains("frida") || maps.contains("gum-js-loop") ||
            maps.contains("Xposed") || maps.contains("substrate") ||
            maps.contains("riru") || maps.contains("zygisk") ||
            maps.contains("xposed") || maps.contains("magisk")
        } catch (_: Exception) { false }
    }


    private fun configureCalls(engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        privacy = MethodChannel(messenger, "nova/nchat/privacy").also { privacyChannel ->
            privacyChannel.setMethodCallHandler { call, result ->
                if (call.method == "secure" && call.arguments is Boolean) {
                    if (call.arguments == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        if (pipAutoEnter) updatePipAutoEnter(false)
                        callPip = false
                        if (inCallPip) moveTaskToBack(true)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(true)
                } else result.notImplemented()
            }
        }
        calls = MethodChannel(messenger, "nova/nchat/calls").also { callChannel ->
            CallForegroundService.onAction = { command, id -> callChannel.invokeMethod(command, id) }
            callChannel.setMethodCallHandler { call, result ->
                val pipSupported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                when (call.method) {
                    "bluetoothPermission" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                    "needsFullScreenPermission" -> result.success(
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
                            getSystemService(android.app.NotificationManager::class.java)?.canUseFullScreenIntent() == false
                    )
                    "openFullScreenPermission" -> {
                        val opened = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            try {
                                startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                                    android.net.Uri.fromParts("package", packageName, null)))
                                true
                            } catch (_: android.content.ActivityNotFoundException) { false }
                            catch (_: SecurityException) { false }
                        } else false
                        result.success(opened)
                    }
                    "supportsPip" -> result.success(pipSupported)
                    "autoPip" -> {
                        callPip = pipSupported && !secureWindow && call.arguments == true
                        updatePipAutoEnter(callPip, 3, 4)
                        result.success(pipSupported)
                    }
                    "enterPip" -> {
                        val entered = if (pipSupported && !secureWindow && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                inCallPip = true
                                enterPictureInPictureMode(PictureInPictureParams.Builder()
                                    .setAspectRatio(Rational(3, 4)).build())
                            } catch (_: RuntimeException) { false }
                        } else false
                        if (!entered) inCallPip = false
                        result.success(entered)
                    }
                    "foreground" -> {
                        if (call.argument<Boolean>("projection") == true && secureWindow) {
                            result.success(false)
                        } else {
                            CallForegroundService.start(this, call, result)
                        }
                    }
                    "update", "avatar" -> result.success(CallForegroundService.update(call))
                    "stop" -> {
                        val stopped = CallForegroundService.stop(this, call.argument<String>("id"))
                        if (stopped) {
                            if (inCallPip) moveTaskToBack(true)
                            if (callPip) updatePipAutoEnter(false)
                            callPip = false
                            inCallPip = false
                        }
                        result.success(stopped)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == NChatCallNotification.RESTORE) {
            calls?.invokeMethod("restore", intent.getStringExtra("id"))
        }
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        TogetherMedia(this, flutterEngine)
        flutterEngine.renderer.addIsDisplayingFlutterUiListener(frameListener)
        configureCalls(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nova/auth").setMethodCallHandler { call, result ->
            if (call.method != "openMail") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                startActivity(Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_EMAIL))
                result.success(true)
            } catch (_: android.content.ActivityNotFoundException) {
                result.success(false)
            } catch (_: SecurityException) {
                result.success(false)
            }
        }
        nchatLocation?.close()
        nchatLocation = NChatLocation(this, flutterEngine.dartExecutor.binaryMessenger)
        nchatVideoExport?.close()
        nchatVideoExport = NChatVideoExport(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        novaWorld?.dispose()
        novaWorld = NovaWorldChannel(this, flutterEngine.dartExecutor.binaryMessenger) {
            if (pipAutoEnter) updatePipAutoEnter(false)
        }
        spatial?.dispose()
        spatial = SpatialChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        audioFxManager?.dispose()
        audioFxManager = AudioFxManager(this, flutterEngine.dartExecutor.binaryMessenger)
        if (!flutterEngine.plugins.has(MusicChannel::class.java)) {
            flutterEngine.plugins.add(MusicChannel())
        }
        voiceNoteAudio?.dispose()
        voiceNoteAudio = VoiceNoteAudioChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        readerBridge?.dispose()
        readerBridge = NovaReaderBridge(flutterEngine.dartExecutor.binaryMessenger)
        launcherIconManager?.dispose()
        launcherIconManager = LauncherIconManager(this, flutterEngine.dartExecutor.binaryMessenger)
        updates?.dispose()
        updates = NovaUpdateChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        novaWorldWindowChannel?.setMethodCallHandler(null)
        novaWorldWindowChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kumaanime.app/nova_world_window")
        novaWorldWindowChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "capture" -> result.success(captureNovaWorldWindow())
                "enter" -> {
                    WindowCompat.setDecorFitsSystemWindows(window, false)
                    setNovaWorldCutout(WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES)
                    hideSystemBars()
                    result.success(null)
                }
                "restore" -> {
                    val snapshot = call.arguments<Map<String, Any>>()
                    if (snapshot == null) {
                        result.error("invalid_snapshot", "Expected a Nova World window snapshot", null)
                        return@setMethodCallHandler
                    }
                    restoreNovaWorldWindow(snapshot)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        nchatDevice?.close()
        nchatDevice = NChatDevice(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kumaanime.app/utils")
        channel.setMethodCallHandler {
                call, result ->
            when (call.method) {
                "readClipboardImage" -> {
                    val clipboard = getSystemService(android.content.Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                    val clip = clipboard.primaryClip
                    val uri = if (clip != null && clip.itemCount > 0) clip.getItemAt(0).uri else null
                    if (uri?.scheme != android.content.ContentResolver.SCHEME_CONTENT) {
                        result.success(null)
                    } else {
                        kotlin.concurrent.thread(name = "nchat-clipboard") {
                            val bytes = try {
                                if (contentResolver.getType(uri)?.startsWith("image/") != true) null
                                else contentResolver.openInputStream(uri)?.use { input ->
                                    val output = java.io.ByteArrayOutputStream()
                                    val buffer = ByteArray(16 * 1024)
                                    while (true) {
                                        val read = input.read(buffer)
                                        if (read < 0) break
                                        if (output.size() + read > 5 * 1024 * 1024) return@use null
                                        output.write(buffer, 0, read)
                                    }
                                    output.toByteArray()
                                }
                            } catch (_: java.io.IOException) { null }
                              catch (_: SecurityException) { null }
                              catch (_: IllegalArgumentException) { null }
                            runOnUiThread { result.success(bytes) }
                        }
                    }
                }
                "deviceId" -> {
                    val id = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)
                    result.success(id)
                }
                "showSystemBars" -> {
                    runOnUiThread {
                        enableEdgeToEdge()
                        val controller = WindowInsetsControllerCompat(window, window.decorView)
                        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
                        controller.show(WindowInsetsCompat.Type.systemBars())
                        isImmersive = false
                    }
                    result.success(null)
                }
                "hideSystemBars" -> {
                    runOnUiThread { hideSystemBars() }
                    result.success(null)
                }
                "setCallMode" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    runOnUiThread {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                            setShowWhenLocked(active)
                            setTurnScreenOn(active)
                        } else {
                            if (active) {
                                window.addFlags(
                                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                                )
                            } else {
                                window.clearFlags(
                                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                                )
                            }
                        }
                    }
                    result.success(null)
                }
                "showOnLockScreen" -> {
                    runOnUiThread {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                            setShowWhenLocked(true)
                            setTurnScreenOn(true)
                            getSystemService(KeyguardManager::class.java)?.requestDismissKeyguard(this, null)
                        } else {
                            window.addFlags(
                                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                                WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
                            )
                        }
                    }
                    result.success(null)
                }
                "clearLockScreenFlags" -> {
                    runOnUiThread {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                            setShowWhenLocked(false)
                            setTurnScreenOn(false)
                        } else {
                            window.clearFlags(
                                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                                WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
                            )
                        }
                    }
                    result.success(null)
                }
                "startCallRingtone" -> {
                    startRingtone(call.argument<Boolean>("sound") != false, call.argument<Boolean>("vibration") != false,
                        call.argument<String>("tone"), call.argument<String>("pattern"))
                    result.success(null)
                }
                "startCallRingback" -> {
                    runOnUiThread { startRingback() }
                    result.success(null)
                }
                "stopCallSounds" -> {
                    runOnUiThread { stopCallSounds() }
                    result.success(null)
                }
                "setCallAudioMode" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    try {
                        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
                        if (active) {
                            audio.mode = AudioManager.MODE_IN_COMMUNICATION
                        } else {
                            // Release the call route before dropping the mode, or media
                            // keeps playing through the earpiece after the call ends.
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                try {
                                    audio.clearCommunicationDevice()
                                } catch (_: Exception) {
                                }
                            } else {
                                @Suppress("DEPRECATION")
                                audio.isSpeakerphoneOn = false
                            }
                            audio.mode = AudioManager.MODE_NORMAL
                        }
                    } catch (_: Exception) {
                    }
                    result.success(null)
                }
                "openCastSettings" -> result.success(openCastSettings(this))
                "setPipAutoEnterEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val numerator = call.argument<Int>("numerator") ?: 16
                    val denominator = call.argument<Int>("denominator") ?: 9
                    runOnUiThread {
                        if (!callPip) updatePipAutoEnter(enabled && !secureWindow, numerator, denominator)
                    }
                    result.success(null)
                }
                "supportsPip" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE))
                "enterPip" -> {
                    if (!secureWindow && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(Rational(16, 9))
                                .build()
                            val entered = enterPictureInPictureMode(params)
                            result.success(entered)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        if (callPip || inCallPip) {
            inCallPip = isInPictureInPictureMode
            calls?.invokeMethod("pip", inCallPip)
        } else if (::channel.isInitialized) channel.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 12+ owns the home gesture via setAutoEnterEnabled.
        if (pipAutoEnter && !secureWindow && Build.VERSION.SDK_INT in Build.VERSION_CODES.O until Build.VERSION_CODES.S && !isInPictureInPictureMode) {
            try {
                val params = PictureInPictureParams.Builder()
                    .setAspectRatio(if (callPip) Rational(3, 4) else Rational(16, 9))
                    .build()
                enterPictureInPictureMode(params)
            } catch (_: IllegalStateException) {
                // The activity may already have stopped during the transition.
            } catch (_: SecurityException) {
                // The system can revoke PiP access independently of device support.
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (updates?.onActivityResult(requestCode) == true) return
        if (novaWorld?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        nchatDevice?.close()
        nchatDevice = null
        flutterEngine.renderer.removeIsDisplayingFlutterUiListener(frameListener)
        CallForegroundService.onAction = null
        calls?.setMethodCallHandler(null)
        calls = null
        privacy?.setMethodCallHandler(null)
        privacy = null
        CallForegroundService.stop(this)
        novaWorld?.dispose()
        novaWorld = null
        novaWorldWindowChannel?.setMethodCallHandler(null)
        novaWorldWindowChannel = null
        spatial?.dispose()
        spatial = null
        audioFxManager?.dispose()
        audioFxManager = null
        voiceNoteAudio?.dispose()
        voiceNoteAudio = null
        nchatLocation?.close()
        nchatLocation = null
        nchatVideoExport?.close()
        nchatVideoExport = null
        readerBridge?.dispose()
        readerBridge = null
        launcherIconManager?.dispose()
        launcherIconManager = null
        updates?.dispose()
        updates = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var nchatLocation: NChatLocation? = null
    private var nchatVideoExport: NChatVideoExport? = null
    private var nchatDevice: NChatDevice? = null

    override fun onDestroy() {
        nchatDevice?.close()
        nchatDevice = null
        stopCallSounds()
        spatial?.dispose()
        spatial = null
        audioFxManager?.dispose()
        audioFxManager = null
        launcherIconManager?.dispose()
        launcherIconManager = null
        super.onDestroy()
    }
}
