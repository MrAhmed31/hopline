import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:nearby_connections/nearby_connections.dart';

import 'package:hopline/protocol/limits.dart';
import 'package:hopline/transport/connection_policy.dart';
import 'package:hopline/transport/mesh_transport.dart';
import 'package:hopline/transport/transport_frame.dart';

/// Android Nearby Connections, strategy P2P_CLUSTER.
///
/// Incoming requests are accepted automatically so a course demo does not
/// need a pairing tap. That choice is part of the threat model: any phone
/// running Hopline nearby can attach.
class NearbyMeshTransport implements MeshTransport {
  NearbyMeshTransport({
    required this.deviceId,
    required this.displayName,
    NearbyClient? client,
    bool Function()? isAndroid,
  }) : _client = client ?? PluginNearbyClient(),
       _isAndroid = isAndroid ?? (() => Platform.isAndroid);

  final String deviceId;
  String displayName;
  final NearbyClient _client;
  final bool Function() _isAndroid;
  final Map<String, String> _endpointToDevice = {};
  final Map<String, String> _deviceToEndpoint = {};
  final Set<String> _pending = {};

  void Function(NeighborEvent event)? _onNeighbor;
  void Function(String fromDeviceId, Uint8List bytes)? _onInbound;
  bool _started = false;

  @override
  Set<String> get currentNeighbors => _deviceToEndpoint.keys.toSet();

  @override
  void listen({
    required void Function(NeighborEvent event) onNeighbor,
    required void Function(String fromDeviceId, Uint8List bytes) onInbound,
  }) {
    _onNeighbor = onNeighbor;
    _onInbound = onInbound;
  }

  @override
  Future<void> start() async {
    if (_started) {
      return;
    }
    if (!_isAndroid()) {
      throw MeshSendException(
        'Nearby Connections is an Android radio. This device cannot join the mesh.',
      );
    }
    try {
      await _startRadio();
    } on PlatformException {
      try {
        await _client.stopAll();
      } on PlatformException {
        // The radio can also reject cleanup when it is unavailable.
      }
      throw MeshSendException(
        'Nearby Connections could not start. Check Bluetooth and location.',
      );
    }
  }

  Future<void> _startRadio() async {
    final advertised = await _client.startAdvertising(
      displayName: displayName,
      onConnectionInitiated: (id, info) {
        unawaited(_onInitiated(id, info));
      },
      onConnectionResult: _onResult,
      onDisconnected: _onDisconnected,
    );
    final discovering = await _client.startDiscovery(
      displayName: displayName,
      onEndpointFound: (id, name, serviceId) {
        unawaited(_onFound(id, name, serviceId));
      },
      onEndpointLost: _onLost,
    );
    if (!advertised || !discovering) {
      await _client.stopAll();
      throw MeshSendException(
        'Nearby Connections did not start. Turn Bluetooth and location on, then try again.',
      );
    }
    _started = true;
  }

  @override
  Future<void> setDisplayName(String name) async {
    displayName = name;
    if (!_started) {
      return;
    }
    await _client.stopAdvertising();
    await _client.stopDiscovery();
    final advertised = await _client.startAdvertising(
      displayName: displayName,
      onConnectionInitiated: (id, info) {
        unawaited(_onInitiated(id, info));
      },
      onConnectionResult: _onResult,
      onDisconnected: _onDisconnected,
    );
    final discovering = await _client.startDiscovery(
      displayName: displayName,
      onEndpointFound: (id, endpointName, serviceId) {
        unawaited(_onFound(id, endpointName, serviceId));
      },
      onEndpointLost: _onLost,
    );
    if (!advertised || !discovering) {
      _started = false;
      throw MeshSendException(
        'Nearby Connections did not restart under the new name.',
      );
    }
  }

  @override
  Future<void> stop() async {
    _started = false;
    await _client.stopAll();
    _endpointToDevice.clear();
    _deviceToEndpoint.clear();
    _pending.clear();
  }

  @override
  Future<void> send(String neighborDeviceId, Uint8List bytes) async {
    final endpoint = _deviceToEndpoint[neighborDeviceId];
    if (endpoint == null) {
      throw MeshSendException('No radio link to $neighborDeviceId');
    }
    if (bytes.length > ProtocolLimits.maxEnvelopeBytes) {
      throw MeshSendException(
        'Envelope is ${bytes.length} bytes; the limit is ${ProtocolLimits.maxEnvelopeBytes}.',
      );
    }
    final frame = TransportFrame(from: deviceId, body: bytes).encode();
    await _client.sendBytes(endpoint, frame);
  }

  Future<void> _onFound(String endpointId, String name, String serviceId) async {
    if (_pending.contains(endpointId) ||
        _endpointToDevice.containsKey(endpointId)) {
      return;
    }
    if (!shouldRequestNearbyConnection(
      localName: displayName,
      remoteName: name,
    )) {
      return;
    }
    _pending.add(endpointId);
    await _client.requestConnection(
      displayName: displayName,
      endpointId: endpointId,
      onConnectionInitiated: (id, info) {
        unawaited(_onInitiated(id, info));
      },
      onConnectionResult: _onResult,
      onDisconnected: _onDisconnected,
    );
  }

  Future<void> _onInitiated(String endpointId, ConnectionInfo info) async {
    await _client.accept(
      endpointId,
      onPayload: _onPayload,
    );
  }

  void _onResult(String endpointId, Status status) {
    if (status != Status.CONNECTED) {
      _pending.remove(endpointId);
      return;
    }
    _pending.remove(endpointId);
    unawaited(
      _client.sendBytes(
        endpointId,
        TransportFrame(from: deviceId).encode(),
      ),
    );
  }

  void _onDisconnected(String endpointId) {
    _pending.remove(endpointId);
    final device = _endpointToDevice.remove(endpointId);
    if (device == null) {
      return;
    }
    _deviceToEndpoint.remove(device);
    _onNeighbor?.call(NeighborEvent(deviceId: device, online: false));
  }

  void _onLost(String? endpointId) {
    if (endpointId == null) {
      return;
    }
    _pending.remove(endpointId);
  }

  void _onPayload(String endpointId, Payload payload) {
    final bytes = payload.bytes;
    if (payload.type != PayloadType.BYTES || bytes == null) {
      return;
    }
    final TransportFrame frame;
    try {
      frame = TransportFrame.decode(bytes);
    } on FormatException {
      return;
    }
    final known = _deviceToEndpoint[frame.from];
    if (known == null) {
      _deviceToEndpoint[frame.from] = endpointId;
      _endpointToDevice[endpointId] = frame.from;
      _onNeighbor?.call(NeighborEvent(deviceId: frame.from, online: true));
    }
    final body = frame.body;
    if (body != null) {
      _onInbound?.call(frame.from, body);
    }
  }
}

/// Narrow view of the plugin so the transport can be described in one place.
abstract class NearbyClient {
  Future<bool> startAdvertising({
    required String displayName,
    required OnConnectionInitiated onConnectionInitiated,
    required OnConnectionResult onConnectionResult,
    required OnDisconnected onDisconnected,
  });

  Future<bool> startDiscovery({
    required String displayName,
    required OnEndpointFound onEndpointFound,
    required OnEndpointLost onEndpointLost,
  });

  Future<void> requestConnection({
    required String displayName,
    required String endpointId,
    required OnConnectionInitiated onConnectionInitiated,
    required OnConnectionResult onConnectionResult,
    required OnDisconnected onDisconnected,
  });

  Future<void> accept(
    String endpointId, {
    required OnPayloadReceived onPayload,
  });

  Future<void> sendBytes(String endpointId, Uint8List bytes);

  Future<void> stopAdvertising();

  Future<void> stopDiscovery();

  Future<void> stopAll();
}

class PluginNearbyClient implements NearbyClient {
  PluginNearbyClient({Nearby? nearby}) : _nearby = nearby ?? Nearby();

  final Nearby _nearby;

  @override
  Future<bool> startAdvertising({
    required String displayName,
    required OnConnectionInitiated onConnectionInitiated,
    required OnConnectionResult onConnectionResult,
    required OnDisconnected onDisconnected,
  }) {
    return _nearby.startAdvertising(
      displayName,
      Strategy.P2P_CLUSTER,
      onConnectionInitiated: onConnectionInitiated,
      onConnectionResult: onConnectionResult,
      onDisconnected: onDisconnected,
      serviceId: ProtocolLimits.serviceId,
    );
  }

  @override
  Future<bool> startDiscovery({
    required String displayName,
    required OnEndpointFound onEndpointFound,
    required OnEndpointLost onEndpointLost,
  }) {
    return _nearby.startDiscovery(
      displayName,
      Strategy.P2P_CLUSTER,
      onEndpointFound: onEndpointFound,
      onEndpointLost: onEndpointLost,
      serviceId: ProtocolLimits.serviceId,
    );
  }

  @override
  Future<void> requestConnection({
    required String displayName,
    required String endpointId,
    required OnConnectionInitiated onConnectionInitiated,
    required OnConnectionResult onConnectionResult,
    required OnDisconnected onDisconnected,
  }) async {
    await _nearby.requestConnection(
      displayName,
      endpointId,
      onConnectionInitiated: onConnectionInitiated,
      onConnectionResult: onConnectionResult,
      onDisconnected: onDisconnected,
    );
  }

  @override
  Future<void> accept(
    String endpointId, {
    required OnPayloadReceived onPayload,
  }) async {
    await _nearby.acceptConnection(
      endpointId,
      onPayLoadRecieved: onPayload,
    );
  }

  @override
  Future<void> sendBytes(String endpointId, Uint8List bytes) {
    return _nearby.sendBytesPayload(endpointId, bytes);
  }

  @override
  Future<void> stopAdvertising() {
    return _nearby.stopAdvertising();
  }

  @override
  Future<void> stopDiscovery() {
    return _nearby.stopDiscovery();
  }

  @override
  Future<void> stopAll() async {
    await _nearby.stopAllEndpoints();
    await _nearby.stopAdvertising();
    await _nearby.stopDiscovery();
  }
}
