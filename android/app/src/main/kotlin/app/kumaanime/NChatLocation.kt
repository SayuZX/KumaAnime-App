package app.kumaanime

import android.app.Activity
import android.content.Intent
import android.location.Address
import android.location.Geocoder
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ResultReceiver
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.Locale
import java.util.concurrent.Executors

class NChatLocation(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "nova/nchat/location")
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val service = Intent(activity, LocationForegroundService::class.java)
    private var closed = false

    init {
        LocationForegroundService.onStop = { id -> channel.invokeMethod("stopped", id) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start(call, result)
                "stop" -> {
                    if (LocationForegroundService.active == call.argument<String>("id")) activity.stopService(service)
                    result.success(null)
                }
                "search" -> search(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val request = Intent(service).apply {
            for (key in listOf("id", "title", "body", "stop")) putExtra(key, call.argument<String>(key))
            putExtra("until", call.argument<Number>("until")!!.toLong())
            putExtra("result", object : ResultReceiver(main) {
                override fun onReceiveResult(code: Int, data: Bundle?) {
                    if (closed) activity.stopService(service) else result.success(code == 1)
                }
            })
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) activity.startForegroundService(request)
            else activity.startService(request)
        } catch (_: RuntimeException) {
            result.success(false)
        }
    }

    private fun search(call: MethodCall, result: MethodChannel.Result) {
        val query = call.argument<String>("query").orEmpty().take(200)
        val lat = call.argument<Double>("lat")
        val lng = call.argument<Double>("lng")
        val locale = Locale.forLanguageTag(call.argument<String>("locale") ?: "en")
        if (!Geocoder.isPresent()) {
            result.error("unavailable", null, null)
            return
        }
        val geocoder = Geocoder(activity.applicationContext, locale)
        fun deliver(addresses: List<Address>?) {
            val places = addresses?.filter { it.hasLatitude() && it.hasLongitude() }?.map { address ->
                val label = address.getAddressLine(0).orEmpty()
                mapOf("lat" to address.latitude, "lng" to address.longitude,
                    "name" to (address.featureName ?: address.locality ?: label.substringBefore(',')), "address" to label)
            }
            main.post {
                if (!closed) {
                    if (places == null) result.error("unavailable", null, null) else result.success(places)
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val listener = object : Geocoder.GeocodeListener {
                override fun onGeocode(addresses: MutableList<Address>) = deliver(addresses)
                override fun onError(errorMessage: String?) = deliver(null)
            }
            if (lat != null && lng != null) geocoder.getFromLocation(lat, lng, 8, listener)
            else geocoder.getFromLocationName(query, 8, listener)
        } else {
            executor.execute {
                try {
                    @Suppress("DEPRECATION")
                    deliver(if (lat != null && lng != null) geocoder.getFromLocation(lat, lng, 8)
                        else geocoder.getFromLocationName(query, 8))
                } catch (_: IOException) {
                    deliver(null)
                }
            }
        }
    }

    fun close() {
        closed = true
        executor.shutdownNow()
        activity.stopService(service)
        LocationForegroundService.onStop = null
        channel.setMethodCallHandler(null)
    }
}
