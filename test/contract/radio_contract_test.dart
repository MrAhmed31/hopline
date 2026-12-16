import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hopline/images/image_transfer.dart';
import 'package:hopline/permissions/mesh_permissions.dart';
import 'package:hopline/permissions/permission_plan.dart';
import 'package:hopline/transport/connection_policy.dart';
import 'package:hopline/transport/mesh_transport.dart';
import 'package:hopline/transport/nearby_transport.dart';
import 'package:image/image.dart' as img;
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  test('a native radio error can be handled and startup can be retried', () async {
    final client = _FakeNearby()..rejectAdvertising = true;
    final transport = NearbyMeshTransport(
      deviceId: 'device-a',
      displayName: 'Ada',
      client: client,
      isAndroid: () => true,
    );

    await expectLater(transport.start(), throwsA(isA<MeshSendException>()));
    expect(client.stoppedAll, 1);
    client.rejectAdvertising = false;
    await transport.start();
    expect(client.advertised, ['Ada']);
  });

  test('Android 11 does not warn about nearby Wi-Fi permission', () async {
    final asked = <Permission>[];
    final permissions = AndroidMeshPermissions(
      sdkInt: 30,
      requester: (permissions) async {
        asked.addAll(permissions);
        return {
          for (final permission in permissions) permission: PermissionStatus.denied,
          Permission.bluetoothScan: PermissionStatus.granted,
          Permission.bluetoothConnect: PermissionStatus.granted,
          Permission.bluetoothAdvertise: PermissionStatus.granted,
          Permission.locationWhenInUse: PermissionStatus.granted,
        };
      },
    );
    final outcome = await permissions.request();
    expect(outcome.granted, isTrue);
    expect(outcome.message, 'Looking for nearby phones.');
    expect(asked, isNot(contains(Permission.nearbyWifiDevices)));
  });

  test('Android 13 warns only when nearby Wi-Fi permission is denied', () async {
    final permissions = AndroidMeshPermissions(
      sdkInt: 33,
      requester: (permissions) async {
        return {
          for (final permission in permissions)
            permission: permission == Permission.nearbyWifiDevices
                ? PermissionStatus.denied
                : PermissionStatus.granted,
        };
      },
    );
    final outcome = await permissions.request();
    expect(outcome.granted, isTrue);
    expect(outcome.message, contains('Nearby Wi-Fi permission was not granted'));
    expect(meshPermissionsForSdk(32), isNot(contains(Permission.nearbyWifiDevices)));
    expect(meshPermissionsForSdk(33), contains(Permission.nearbyWifiDevices));
    expect(nearbyWifiWarning(sdkInt: 32, granted: false), isEmpty);
    expect(nearbyWifiWarning(sdkInt: 33, granted: true), isEmpty);
  });

  test('the lower display name is the one that requests the link', () {
    expect(
      shouldRequestNearbyConnection(localName: 'Ada', remoteName: 'Bea'),
      isTrue,
    );
    expect(
      shouldRequestNearbyConnection(localName: 'Bea', remoteName: 'Ada'),
      isFalse,
    );
    expect(
      shouldRequestNearbyConnection(localName: 'Ada', remoteName: 'Ada'),
      isTrue,
    );
  });

  test('renaming restarts advertising with the new endpoint name', () async {
    final client = _FakeNearby();
    final transport = NearbyMeshTransport(
      deviceId: 'device-a',
      displayName: 'Old Name',
      client: client,
      isAndroid: () => true,
    );
    await transport.start();
    await transport.setDisplayName('New Name');
    expect(client.advertised, ['Old Name', 'New Name']);
    expect(client.stoppedAdvertising, 1);
    expect(client.stoppedDiscovery, 1);
  });

  test('a compressed picture round-trips through chunks', () {
    final source = img.Image(width: 1280, height: 640);
    img.fill(source, color: img.ColorRgb8(20, 80, 40));
    final raw = Uint8List.fromList(img.encodePng(source));
    final jpeg = ImageTransfer.compress(raw);
    expect(jpeg, isNotNull);
    expect(jpeg!.length, lessThanOrEqualTo(96 * 1024));
    final decoded = img.decodeImage(jpeg)!;
    expect(decoded.width, 1024);
    expect(decoded.height, 512);
    expect(ImageTransfer.compress(raw, maxEdge: 64, maxBytes: 1), isNull);
    final parts = ImageTransfer.split(jpeg, chunkSize: 100);
    expect(ImageTransfer.join(parts), jpeg);
  });
}

class _FakeNearby implements NearbyClient {
  final advertised = <String>[];
  var rejectAdvertising = false;
  var stoppedAll = 0;
  var stoppedAdvertising = 0;
  var stoppedDiscovery = 0;

  @override
  Future<bool> startAdvertising({
    required String displayName,
    required OnConnectionInitiated onConnectionInitiated,
    required OnConnectionResult onConnectionResult,
    required OnDisconnected onDisconnected,
  }) async {
    if (rejectAdvertising) {
      throw PlatformException(code: 'Failure', message: '8007: STATUS_RADIO_ERROR');
    }
    advertised.add(displayName);
    return true;
  }

  @override
  Future<bool> startDiscovery({
    required String displayName,
    required OnEndpointFound onEndpointFound,
    required OnEndpointLost onEndpointLost,
  }) async {
    return true;
  }

  @override
  Future<void> requestConnection({
    required String displayName,
    required String endpointId,
    required OnConnectionInitiated onConnectionInitiated,
    required OnConnectionResult onConnectionResult,
    required OnDisconnected onDisconnected,
  }) async {}

  @override
  Future<void> accept(
    String endpointId, {
    required OnPayloadReceived onPayload,
  }) async {}

  @override
  Future<void> sendBytes(String endpointId, Uint8List bytes) async {}

  @override
  Future<void> stopAdvertising() async {
    stoppedAdvertising += 1;
  }

  @override
  Future<void> stopDiscovery() async {
    stoppedDiscovery += 1;
  }

  @override
  Future<void> stopAll() async {
    stoppedAll++;
  }
}
