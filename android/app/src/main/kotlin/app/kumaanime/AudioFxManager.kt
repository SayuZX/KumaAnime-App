package app.kumaanime

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.audiofx.AudioEffect
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.Virtualizer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.ln
import kotlin.math.roundToInt
import kotlin.math.sqrt

class AudioFxManager(private val context: Context, messenger: BinaryMessenger) {

    companion object {
        private val SPEECH_CUTOFFS = floatArrayOf(300f, 1000f, 4000f, 20000f)
        private val SPEECH_GAINS = floatArrayOf(0f, 2f, 5f, 0f)
    }

    private val channel = MethodChannel(messenger, "kumaanime.app/audiofx")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private var sessionId = 0
    private var dynamics: DynamicsProcessing? = null
    private var dynamicsBandCount = 0
    private var legacyEq: Equalizer? = null
    private var virtualizer: Virtualizer? = null
    private var virtualizerRouteSupported = false
    private var lastArgs: Map<*, *>? = null
    private var deviceCallback: AudioDeviceCallback? = null
    private var disposed = false
    private var fxStatus = fxResult("idle")

    init {
        channel.setMethodCallHandler { call, result -> onMethodCall(call, result) }
        registerDeviceCallback()
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "attach" -> result.success(attach((call.arguments as? Map<*, *>)?.get("sessionId")))
            "detach" -> {
                detach()
                result.success(null)
            }
            "applyFx" -> result.success(publishStatus(applyFx(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())))
            "getActiveAudioDevice" -> result.success(activeOutputDevice())
            else -> result.notImplemented()
        }
    }

    private fun attach(value: Any?): Boolean {
        val id = when (value) {
            is Int -> value.takeIf { it > 0 }
            is Long -> value.takeIf { it in 1..Int.MAX_VALUE.toLong() }?.toInt()
            else -> null
        }
        if (id == null || disposed) {
            detach()
            return false
        }
        if (id == sessionId) return true
        releaseEffects()
        lastArgs = null
        sessionId = id
        publishStatus(fxResult("idle"))
        return true
    }

    private fun detach() {
        releaseEffects()
        lastArgs = null
        sessionId = 0
        publishStatus(fxResult("idle"))
    }

    private fun fxResult(
        mode: String,
        applied: Boolean = false,
        error: String? = null,
        equalizer: Boolean = false,
        preamp: Boolean = false,
        dialogue: Boolean = false,
        virtualizer: Boolean = false,
    ): Map<String, Any?> = mapOf(
        "sessionId" to sessionId,
        "applied" to applied,
        "mode" to mode,
        "error" to error,
        "equalizer" to equalizer,
        "preamp" to preamp,
        "dialogue" to dialogue,
        "virtualizer" to virtualizer,
    )

    private fun publishStatus(status: Map<String, Any?>): Map<String, Any?> {
        fxStatus = status
        if (!disposed) {
            try { channel.invokeMethod("onFxStatusChanged", status) } catch (_: Exception) {}
        }
        return status
    }

    private fun failFx(error: String): Map<String, Any?> {
        releaseEffects()
        lastArgs = null
        return fxResult(if (sessionId > 0) "off" else "idle", error = error)
    }

    private fun releaseEffect(effect: AudioEffect?) {
        if (effect == null) return
        try { effect.setControlStatusListener(null) } catch (_: Exception) {}
        try { if (effect.hasControl()) effect.setEnabled(false) } catch (_: Exception) {}
        try { effect.release() } catch (_: Exception) {}
    }

    private fun releaseVirtualizer() {
        val effect = virtualizer
        virtualizer = null
        virtualizerRouteSupported = false
        releaseEffect(effect)
    }

    private fun releaseEffects() {
        val dp = dynamics
        val eq = legacyEq
        dynamics = null
        dynamicsBandCount = 0
        legacyEq = null
        releaseEffect(dp)
        releaseEffect(eq)
        releaseVirtualizer()
    }

    private fun watchControl(effect: AudioEffect) {
        effect.setControlStatusListener { changed, hasControl ->
            if (!hasControl) mainHandler.post {
                if (disposed) return@post
                if (changed === virtualizer) {
                    val requested = ((lastArgs?.get("virtualizer") as? Number)?.toDouble() ?: 0.0) > 0.0
                    releaseVirtualizer()
                    publishStatus(fxStatus + mapOf(
                        "virtualizer" to false,
                        "error" to if (requested) "Virtualizer control lost" else fxStatus["error"],
                    ))
                } else if (changed === dynamics || changed === legacyEq) {
                    publishStatus(failFx("Audio effect control lost"))
                }
            }
        }
    }

    private fun setEffectEnabled(effect: AudioEffect, enabled: Boolean) {
        check(effect.hasControl()) { "Audio effect control unavailable" }
        check(effect.setEnabled(enabled) == AudioEffect.SUCCESS && effect.enabled == enabled) {
            "Audio effect could not be ${if (enabled) "enabled" else "disabled"}"
        }
    }

    private fun boundedNumber(value: Any?, name: String, min: Double, max: Double): Double {
        val number = (value as? Number)?.toDouble()
        require(number != null && number.isFinite() && number in min..max) {
            "$name must be finite and within $min..$max"
        }
        return number
    }

    private fun bandValues(args: Map<*, *>, name: String, min: Double, max: Double): List<Double> {
        val values = args[name] as? List<*> ?: throw IllegalArgumentException("$name must be a list")
        require(values.size in 1..20) { "$name must contain 1..20 bands" }
        return values.map { boundedNumber(it, name, min, max) }
    }

    private fun applyFx(args: Map<*, *>): Map<String, Any?> {
        try {
            val enabled = args["enabled"] as? Boolean
                ?: throw IllegalArgumentException("enabled must be a boolean")
            if (!enabled) {
                releaseEffects()
                lastArgs = null
                return fxResult("off", applied = true)
            }
            if (disposed || sessionId <= 0) return failFx("No audio session attached")

            val bandFreqs = bandValues(args, "bandFreqs", 20.0, 20000.0)
            val bandGains = bandValues(args, "bandGains", -12.0, 12.0)
            require(bandFreqs.size == bandGains.size) { "Band frequencies and gains must match" }
            for (i in 1 until bandFreqs.size) {
                require(bandFreqs[i] > bandFreqs[i - 1]) { "Band frequencies must be strictly increasing" }
            }
            val preampDb = boundedNumber(args["preampDb"] ?: 0.0, "preampDb", -12.0, 12.0)
            val strength = boundedNumber(args["virtualizer"] ?: 0.0, "virtualizer", 0.0, 1.0)
            val dialogue = boundedNumber(args["dialogue"] ?: 0.0, "dialogue", 0.0, 1.0)
            var mode = "off"
            var dynamicsFailure: String? = null
            var supportsDialogue = false
            // Keep the successful fallback for this session instead of retrying failed DSP per slider tick.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && legacyEq == null) {
                try {
                    buildDynamics(bandFreqs, bandGains, preampDb, dialogue)
                    mode = "dynamics"
                    supportsDialogue = true
                } catch (e: Exception) {
                    dynamicsFailure = "dynamics: ${e.message ?: e::class.java.simpleName}"
                    releaseEffects()
                }
            }
            if (mode == "off") {
                try {
                    supportsDialogue = applyLegacy(bandFreqs, bandGains, dialogue)
                    mode = "legacy"
                } catch (e: Exception) {
                    val error = "legacy: ${e.message ?: e::class.java.simpleName}"
                    return failFx(if (dynamicsFailure == null) error else "$dynamicsFailure; $error")
                }
            }

            var failure: String? = if (mode == "legacy" && preampDb != 0.0) {
                "Preamp unavailable with the legacy equalizer"
            } else null
            if (!supportsDialogue && dialogue > 0.0) {
                val error = "Dialogue shaping unavailable with this equalizer"
                failure = if (failure == null) error else "$failure; $error"
            }
            var supportsVirtualizer = false
            try {
                applyVirtualizer(strength)
                supportsVirtualizer = true
            } catch (e: Exception) {
                releaseVirtualizer()
                if (strength > 0.0) {
                    val error = "virtualizer: ${e.message ?: e::class.java.simpleName}"
                    failure = if (failure == null) error else "$failure; $error"
                }
            }
            lastArgs = args
            return fxResult(
                mode,
                applied = true,
                error = failure,
                equalizer = true,
                preamp = mode == "dynamics",
                dialogue = supportsDialogue,
                virtualizer = supportsVirtualizer,
            )
        } catch (e: Exception) {
            return failFx(e.message ?: e::class.java.simpleName)
        }
    }

    private fun buildDynamics(
        bandFreqs: List<Double>,
        gains: List<Double>,
        preampDb: Double,
        dialogue: Double,
    ) {
        check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
        val bandCount = bandFreqs.size
        if (dynamics == null || dynamicsBandCount != bandCount) {
            val previous = dynamics
            dynamics = null
            dynamicsBandCount = 0
            releaseEffect(previous)
            val config = DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                2,
                true, bandCount,
                false, 0,
                true, 4,
                true,
            ).setLimiterAllChannelsTo(
                DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -2f, 0f),
            ).build()
            dynamics = DynamicsProcessing(0, sessionId, config)
            dynamicsBandCount = bandCount
            watchControl(dynamics!!)
        }
        val dp = dynamics ?: throw IllegalStateException("DynamicsProcessing unavailable")
        check(dp.hasControl()) { "DynamicsProcessing control unavailable" }
        for (i in 0 until bandCount) {
            val cutoff = if (i < bandCount - 1) {
                sqrt(bandFreqs[i] * bandFreqs[i + 1]).toFloat()
            } else 20000f
            dp.setPreEqBandAllChannelsTo(i, DynamicsProcessing.EqBand(true, cutoff, gains[i].toFloat()))
        }
        for (i in SPEECH_CUTOFFS.indices) {
            dp.setPostEqBandAllChannelsTo(i, DynamicsProcessing.EqBand(
                true, SPEECH_CUTOFFS[i], (SPEECH_GAINS[i] * dialogue).toFloat(),
            ))
        }
        dp.setInputGainAllChannelsTo(preampDb.toFloat())
        setEffectEnabled(dp, true)
    }

    private fun applyLegacy(bandFreqs: List<Double>, gains: List<Double>, dialogue: Double): Boolean {
        if (legacyEq == null) {
            legacyEq = Equalizer(0, sessionId)
            watchControl(legacyEq!!)
        }
        val eq = legacyEq ?: throw IllegalStateException("Equalizer unavailable")
        check(eq.hasControl()) { "Equalizer control unavailable" }
        val bands = eq.numberOfBands.toInt()
        val range = eq.bandLevelRange
        check(bands > 0 && range.size == 2 && range[0] < range[1]) { "Equalizer has no usable bands" }
        val minLevel = range[0].toInt()
        val maxLevel = range[1].toInt()
        var supportsDialogue = false
        for (b in 0 until bands) {
            val center = eq.getCenterFreq(b.toShort()) / 1000.0
            check(center > 0.0) { "Equalizer returned an invalid band frequency" }
            // Match the DynamicsProcessing speech bands using the hardware EQ's available centers.
            val speechGain = when {
                center < 300.0 -> 0.0
                center < 1000.0 -> 2.0
                center <= 4000.0 -> 5.0
                else -> 0.0
            }
            if (speechGain > 0.0 && maxLevel > 0) supportsDialogue = true
            val gain = interpolateGain(bandFreqs, gains, center) + speechGain * dialogue
            eq.setBandLevel(b.toShort(), (gain * 100).roundToInt().coerceIn(minLevel, maxLevel).toShort())
        }
        setEffectEnabled(eq, true)
        // LoudnessEnhancer cannot attenuate: it is not a replacement for a bipolar preamp.
        return supportsDialogue
    }

    private fun applyVirtualizer(strength: Double) {
        if (virtualizer == null) {
            virtualizer = Virtualizer(0, sessionId)
            watchControl(virtualizer!!)
        }
        val effect = virtualizer ?: throw IllegalStateException("Virtualizer unavailable")
        check(effect.hasControl()) { "Virtualizer control unavailable" }
        check(effect.strengthSupported) { "Adjustable strength unsupported" }
        if (strength > 0.0 || !virtualizerRouteSupported) {
            effect.setStrength((strength * 1000).roundToInt().toShort())
            setEffectEnabled(effect, true)
            // Query the effect's actual route, not the list of merely connected output devices.
            val mode = effect.virtualizationMode
            check((mode == Virtualizer.VIRTUALIZATION_MODE_BINAURAL ||
                mode == Virtualizer.VIRTUALIZATION_MODE_TRANSAURAL) &&
                effect.canVirtualize(AudioFormat.CHANNEL_OUT_STEREO, mode)) {
                "Current output device does not support virtualization"
            }
            virtualizerRouteSupported = true
        }
        if (strength == 0.0) setEffectEnabled(effect, false)
    }

    private fun interpolateGain(freqs: List<Double>, gains: List<Double>, target: Double): Double {
        val n = minOf(freqs.size, gains.size)
        if (n == 0) return 0.0
        if (target <= freqs[0]) return gains[0]
        if (target >= freqs[n - 1]) return gains[n - 1]
        val logT = ln(target)
        for (i in 0 until n - 1) {
            val lo = ln(freqs[i])
            val hi = ln(freqs[i + 1])
            if (logT in lo..hi) {
                val t = (logT - lo) / (hi - lo)
                return gains[i] + (gains[i + 1] - gains[i]) * t
            }
        }
        return gains[n - 1]
    }

    private fun deviceKey(info: AudioDeviceInfo): String {
        val product = info.productName?.toString()?.takeIf { it.isNotBlank() } ?: "unknown"
        return "${info.type}:$product"
    }

    private fun deviceTypeLabel(type: Int): String = when (type) {
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bluetooth"
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET -> "headset"
        AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
        AudioDeviceInfo.TYPE_HDMI -> "hdmi"
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
        else -> "unknown"
    }

    private fun preferredOutput(): AudioDeviceInfo? {
        val outputs = try {
            audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        } catch (_: Exception) {
            return null
        }
        val priority = listOf(
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_HDMI,
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER,
        )
        for (type in priority) {
            outputs.firstOrNull { it.type == type }?.let { return it }
        }
        return outputs.firstOrNull()
    }

    private fun activeOutputDevice(): Map<String, String> {
        val device = preferredOutput() ?: return mapOf(
            "key" to "default", "name" to "Default", "type" to "unknown",
        )
        return mapOf(
            "key" to deviceKey(device),
            "name" to (device.productName?.toString() ?: "Default"),
            "type" to deviceTypeLabel(device.type),
        )
    }

    private fun registerDeviceCallback() {
        val callback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) {
                notifyDeviceChanged()
            }

            override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) {
                notifyDeviceChanged()
            }
        }
        try {
            audioManager.registerAudioDeviceCallback(callback, mainHandler)
            deviceCallback = callback
        } catch (_: Exception) {}
    }

    private fun notifyDeviceChanged() {
        mainHandler.post {
            if (disposed) return@post
            releaseVirtualizer()
            lastArgs?.let { publishStatus(applyFx(it)) }
            try { channel.invokeMethod("onAudioDeviceChanged", activeOutputDevice()) } catch (_: Exception) {}
        }
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        detach()
        mainHandler.removeCallbacksAndMessages(null)
        deviceCallback?.let {
            try { audioManager.unregisterAudioDeviceCallback(it) } catch (_: Exception) {}
        }
        deviceCallback = null
        channel.setMethodCallHandler(null)
    }
}
