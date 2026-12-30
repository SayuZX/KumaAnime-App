package app.kumaanime.spatial

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper

internal class AudioDeviceManager(context: Context, private val changed: () -> Unit) : AudioDeviceCallback() {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
    private val main = Handler(Looper.getMainLooper())
    private val refresh = Runnable { changed() }
    private var connected = false
    private val stereo = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).setSampleRate(48000).build()

    init {
        try {
            audio?.registerAudioDeviceCallback(this, main)
            connected = true
        } catch (_: SecurityException) { /* Query the active track directly. */ }
    }

    override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) = refreshRoute()
    override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) = refreshRoute()

    private fun refreshRoute() {
        if (!connected) return
        main.removeCallbacks(refresh)
        main.postDelayed(refresh, 120)
    }

    fun playbackAllowed() = audio?.mode == AudioManager.MODE_NORMAL

    fun output(track: AudioTrack?): AudioDeviceInfo? = try {
        track?.routedDevice ?: if (audio != null && Build.VERSION.SDK_INT >= 33) {
            audio.getAudioDevicesForAttributes(attributes).singleOrNull()
        } else {
            // With multiple connected sinks it is unsafe to assume Bluetooth is selected.
            audio?.getDevices(AudioManager.GET_DEVICES_OUTPUTS)?.singleOrNull()
        }
    } catch (_: SecurityException) { null } catch (_: IllegalStateException) { null }

    fun systemSpatial(): Boolean {
        if (Build.VERSION.SDK_INT < 33 || audio == null) return false
        return try {
            val spatializer = audio.spatializer
            spatializer.isEnabled && spatializer.isAvailable && spatializer.canBeSpatialized(attributes, stereo)
        } catch (_: UnsupportedOperationException) { false }
          catch (_: IllegalStateException) { false }
          catch (_: SecurityException) { false }
    }

    fun route(device: AudioDeviceInfo?) = when (device?.type) {
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER,
        AudioDeviceInfo.TYPE_BLE_BROADCAST, AudioDeviceInfo.TYPE_HEARING_AID -> "bluetooth"
        AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_LINE_ANALOG -> "wired"
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE -> "speaker"
        AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_ACCESSORY,
        AudioDeviceInfo.TYPE_USB_DEVICE -> "usb"
        AudioDeviceInfo.TYPE_HDMI, AudioDeviceInfo.TYPE_HDMI_ARC, AudioDeviceInfo.TYPE_HDMI_EARC -> "hdmi"
        else -> "unknown"
    }

    fun close() {
        if (connected) audio?.unregisterAudioDeviceCallback(this)
        connected = false
        main.removeCallbacks(refresh)
    }
}
