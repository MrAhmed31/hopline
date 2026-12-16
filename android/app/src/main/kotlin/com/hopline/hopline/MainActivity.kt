package com.hopline.hopline

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var locationStream: LocationStream? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val location = LocationStream(this)
        locationStream = location
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hopline/location")
            .setStreamHandler(location)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hopline/radio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    "bluetoothEnabled" -> result.success(isBluetoothOn())
                    "locationEnabled" -> result.success(isLocationOn())
                    "requestEnableBluetooth" -> {
                        requestBluetooth(result)
                    }
                    "requestEnableLocation" -> {
                        startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                        result.success(null)
                    }
                    "startMeshService" -> {
                        MeshForegroundService.start(this)
                        result.success(null)
                    }
                    "stopMeshService" -> {
                        MeshForegroundService.stop(this)
                        result.success(null)
                    }
                    "serviceRunning" -> result.success(MeshForegroundService.running)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onStop() {
        locationStream?.stop()
        super.onStop()
    }

    private fun isBluetoothOn(): Boolean {
        return try {
            val manager = getSystemService(BluetoothManager::class.java)
            manager?.adapter?.isEnabled == true
        } catch (_: SecurityException) {
            false
        }
    }

    private fun isLocationOn(): Boolean {
        val manager = getSystemService(LocationManager::class.java) ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            manager.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    @Suppress("DEPRECATION")
    private fun requestBluetooth(result: MethodChannel.Result) {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            result.error("permission", "Allow nearby devices before turning on Bluetooth.", null)
            return
        }
        try {
            startActivity(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
            result.success(null)
        } catch (_: SecurityException) {
            result.error("permission", "Allow nearby devices before turning on Bluetooth.", null)
        }
    }
}
