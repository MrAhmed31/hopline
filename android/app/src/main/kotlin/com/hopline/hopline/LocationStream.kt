package com.hopline.hopline

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import io.flutter.plugin.common.EventChannel

class LocationStream(context: Context) : EventChannel.StreamHandler, LocationListener {
    private val app = context.applicationContext
    private val manager = app.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
    private var sink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        if (app.checkPermission(Manifest.permission.ACCESS_FINE_LOCATION, Process.myPid(), Process.myUid()) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            events.error("permission", "Allow precise location in Android settings.", null)
            events.endOfStream()
            return
        }
        sink = events
        try {
            val gps = manager
            if (gps == null || !gps.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                stop("Turn on location services to use GPS.")
                return
            }
            gps.requestLocationUpdates(
                LocationManager.GPS_PROVIDER, 1000L, 0f, this, Looper.getMainLooper(),
            )
        } catch (_: SecurityException) {
            stop("Allow precise location in Android settings.")
        } catch (_: IllegalArgumentException) {
            stop("GPS is unavailable on this phone.")
        }
    }

    override fun onLocationChanged(location: Location) {
        val ageNanos = SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos
        if (ageNanos in 0..10_000_000_000L && location.hasAccuracy() && location.accuracy <= 40f) {
            sink?.success(listOf(location.latitude, location.longitude))
        }
    }

    override fun onProviderDisabled(provider: String) {
        stop("GPS was turned off.")
    }

    override fun onProviderEnabled(provider: String) = Unit

    @Deprecated("Required by Android versions before API 29")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

    override fun onCancel(arguments: Any?) {
        stop()
    }

    fun stop(message: String? = null) {
        val active = sink ?: return
        sink = null
        manager?.removeUpdates(this)
        if (message != null) {
            active.error("gps_stopped", message, null)
        }
        active.endOfStream()
    }
}
