import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hopline/domain/shared_location.dart';
import 'package:permission_handler/permission_handler.dart';

class LocationPlatform {
  static const _channel = EventChannel('com.hopline/location');

  static bool get isSupported =>
      defaultTargetPlatform == TargetPlatform.android;

  static Future<SharedLocation> currentLocation() async =>
      (await updates()).first;

  static Future<Stream<SharedLocation>> updates() async {
    final permission = await Permission.locationWhenInUse.request();
    if (!permission.isGranted) {
      throw PlatformException(
        code: 'permission',
        message: 'Allow location access in Android settings.',
      );
    }
    return _channel
        .receiveBroadcastStream()
        .map((fix) {
          final coordinates = fix as List<Object?>;
          return SharedLocation.fromCoordinates(
            coordinates[0] as double,
            coordinates[1] as double,
          )!;
        })
        .timeout(
          const Duration(seconds: 30),
          onTimeout: (sink) {
            sink.addError(
              PlatformException(
                code: 'no_fix',
                message: 'No GPS fix yet. Try moving to an open area.',
              ),
            );
            sink.close();
          },
        );
  }
}
