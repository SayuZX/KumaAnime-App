package app.kumaanime

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

@Suppress("DEPRECATION")
internal class VoiceNoteAudioChannel(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.kumaanime/voice-note")
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val handler = Handler(Looper.getMainLooper())
    private var focus: AudioFocusRequest? = null
    private var selected: String? = null
    private val listener = AudioManager.OnAudioFocusChangeListener { change ->
        if (change < 0 && selected != null) channel.invokeMethod("lost", null)
    }
    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) {
            if (selected == null) return
            if (removed.any { it.isSink && (bluetooth(it) || it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                        it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES || it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                        it.type == AudioDeviceInfo.TYPE_USB_HEADSET || it.type == AudioDeviceInfo.TYPE_USB_DEVICE) }) {
                channel.invokeMethod("lost", null)
            }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "outputs" -> result.success(outputs().mapNotNull(::route).distinct())
                    "activate" -> result.success(activate(call.arguments as String))
                    "release" -> {
                        release()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: SecurityException) {
                release()
                result.error("audio_permission", error.message, null)
            } catch (error: IllegalArgumentException) {
                release()
                result.error("audio_device", error.message, null)
            }
        }
    }

    private fun outputs(): List<AudioDeviceInfo> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        audio.availableCommunicationDevices
    } else {
        audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).toList()
    }

    private fun bluetooth(device: AudioDeviceInfo) = device.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
        (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && device.type == AudioDeviceInfo.TYPE_BLE_HEADSET)

    private fun route(device: AudioDeviceInfo): String? = when {
        device.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "earpiece"
        device.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
        bluetooth(device) -> "bluetooth"
        else -> null
    }

    private fun activate(output: String): Boolean {
        release()
        selected = output
        val explicit = output != "automatic"
        if (explicit) {
            val device = outputs().firstOrNull { route(it) == output }
            if (device == null) {
                release()
                return false
            }
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (!audio.setCommunicationDevice(device)) {
                    release()
                    return false
                }
            } else {
                audio.isSpeakerphoneOn = output == "speaker"
                if (output == "bluetooth") {
                    audio.startBluetoothSco()
                    audio.isBluetoothScoOn = true
                }
            }
        }
        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attributes = AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .setUsage(if (explicit) AudioAttributes.USAGE_VOICE_COMMUNICATION else AudioAttributes.USAGE_MEDIA)
                .build()
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes)
                .setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(listener, handler)
                .build()
            focus = request
            audio.requestAudioFocus(request)
        } else {
            audio.requestAudioFocus(listener, if (explicit) AudioManager.STREAM_VOICE_CALL else AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        }
        if (granted != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            release()
            return false
        }
        audio.registerAudioDeviceCallback(devices, handler)
        return true
    }

    private fun release() {
        val output = selected ?: return
        selected = null
        audio.unregisterAudioDeviceCallback(devices)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focus?.let { audio.abandonAudioFocusRequest(it) }
            focus = null
        } else {
            audio.abandonAudioFocus(listener)
        }
        if (output == "automatic") return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audio.clearCommunicationDevice()
            } else {
                if (output == "bluetooth") {
                    audio.isBluetoothScoOn = false
                    audio.stopBluetoothSco()
                }
                audio.isSpeakerphoneOn = false
            }
        } catch (_: SecurityException) {
            // A paired headset's permission can be revoked while it is in use.
        } finally {
            audio.mode = AudioManager.MODE_NORMAL
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        release()
    }
}
