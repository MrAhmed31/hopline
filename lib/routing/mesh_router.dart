import 'dart:async';
import 'dart:typed_data';

import 'package:hopline/domain/envelope.dart';
import 'package:hopline/protocol/limits.dart';
import 'package:hopline/transport/mesh_transport.dart';

typedef SeenCallback = void Function(String id);
typedef EnvelopeCallback = void Function(Envelope envelope);

/// Floods envelopes, drops duplicates, and queues what cannot leave yet.
class MeshRouter {
  MeshRouter({
    required this.localId,
    required this.transport,
    required this.onDeliver,
    this.onSeen,
    this.onOutboxAdded,
    this.onOutboxRemoved,
    this.onRelayAdded,
    this.onRelayRemoved,
    this.onNeighbor,
    this.onAckRefresh,
    Set<String>? seen,
  }) : _seen = seen ?? <String>{},
       _confirmed = Set<String>.of(seen ?? const <String>{});

  final String localId;
  final MeshTransport transport;
  final void Function(Envelope envelope) onDeliver;
  final SeenCallback? onSeen;
  final EnvelopeCallback? onOutboxAdded;
  final void Function(String id)? onOutboxRemoved;
  final EnvelopeCallback? onRelayAdded;
  final void Function(String id)? onRelayRemoved;
  final void Function(String deviceId, bool online)? onNeighbor;

  /// A confirmed unicast came back. The session may send another authenticated ack.
  final void Function(Envelope envelope)? onAckRefresh;
  final Set<String> _seen;
  final Set<String> _confirmed;
  final List<Envelope> _outbox = [];
  final List<Envelope> _relay = [];

  List<Envelope> get outbox => List.unmodifiable(_outbox);
  List<Envelope> get relayQueue => List.unmodifiable(_relay);

  void start() {
    transport.listen(
      onNeighbor: _onNeighbor,
      onInbound: _onInbound,
    );
    for (final id in transport.currentNeighbors) {
      _onNeighbor(NeighborEvent(deviceId: id, online: true));
    }
  }

  void restoreOutbox(Iterable<Envelope> envelopes) {
    for (final envelope in envelopes) {
      if (_outbox.any((item) => item.id == envelope.id)) {
        continue;
      }
      _outbox.add(envelope);
    }
  }

  void restoreRelay(Iterable<Envelope> envelopes) {
    for (final envelope in envelopes) {
      _rememberRelay(envelope, notify: false);
    }
  }

  void originate(Envelope envelope, {bool awaitAck = false}) {
    final stamped = envelope.path.isEmpty
        ? envelope.copyWith(path: [localId])
        : envelope;
    final bytes = stamped.encode();
    if (bytes.length > ProtocolLimits.maxEnvelopeBytes) {
      throw MeshSendException(
        'Envelope is ${bytes.length} bytes; the limit is ${ProtocolLimits.maxEnvelopeBytes}.',
      );
    }
    _markSeen(stamped.id);
    if (awaitAck) {
      _outbox.add(stamped);
      onOutboxAdded?.call(stamped);
    }
    _flood(stamped);
  }

  void retryPending() {
    _flush();
  }

  /// The session decrypted and stored this unicast. Later copies only refresh the ack.
  void noteAccepted(String messageId) {
    _confirmed.add(messageId);
    _markSeen(messageId);
  }

  /// The seal on an ack opened. Drop the matching outbox row.
  void acceptAck(String messageId) {
    _removeOutbox(messageId);
  }

  /// A damaged copy should not block the sender's retry of the same id.
  void forgetSeen(String messageId) {
    if (_confirmed.contains(messageId)) {
      return;
    }
    _seen.remove(messageId);
  }

  void _onNeighbor(NeighborEvent event) {
    onNeighbor?.call(event.deviceId, event.online);
    if (event.online) {
      _flush();
    }
  }

  void _onInbound(String from, Uint8List bytes) {
    final Envelope incoming;
    try {
      incoming = Envelope.decode(bytes);
    } on FormatException {
      return;
    }
    _receive(from, incoming);
  }

  void _receive(String from, Envelope incoming) {
    if (incoming.version != ProtocolLimits.version ||
        incoming.ttl < 0 ||
        incoming.path.length > ProtocolLimits.maxPath ||
        incoming.id.isEmpty ||
        incoming.originId.isEmpty ||
        incoming.path.contains(localId)) {
      return;
    }
    final localDm =
        incoming.kind == MessageKind.dm && incoming.destinationId == localId;
    if (_seen.contains(incoming.id)) {
      if (localDm && _confirmed.contains(incoming.id)) {
        onAckRefresh?.call(incoming);
        return;
      }
      // A retry keeps the same id. Relays must still carry it or a lost
      // ack can never be repaired past the first hop. Delivery stays once.
      if (incoming.destinationId != null &&
          incoming.destinationId != localId &&
          incoming.ttl > 1) {
        _flood(
          incoming.copyWith(
            ttl: incoming.ttl - 1,
            hops: incoming.hops + 1,
            path: [...incoming.path, localId],
          ),
          except: from,
        );
      }
      return;
    }
    // A unicast for this phone is marked seen only after the session
    // decrypts it. A damaged copy must not block the sender's retry,
    // and it must not be acknowledged.
    if (!localDm) {
      _markSeen(incoming.id);
    }
    final env = incoming.copyWith(
      ttl: incoming.ttl - 1,
      hops: incoming.hops + 1,
      path: [...incoming.path, localId],
    );
    final forMe = env.destinationId == null || env.destinationId == localId;
    if (forMe) {
      onDeliver(env);
    }
    if (env.destinationId != localId && env.ttl > 0) {
      _flood(env, except: from);
    }
  }

  void _flood(Envelope envelope, {String? except}) {
    final targets = transport.currentNeighbors
        .where((id) => id != except && !envelope.path.contains(id))
        .toList();
    if (targets.isEmpty) {
      _rememberRelay(envelope);
      return;
    }
    final bytes = envelope.encode();
    if (bytes.length > ProtocolLimits.maxEnvelopeBytes) {
      return;
    }
    for (final id in targets) {
      unawaited(
        transport.send(id, bytes).then<void>(
          (_) {},
          onError: (Object _) => _rememberRelay(envelope),
        ),
      );
    }
  }

  void _flush() {
    final relays = List<Envelope>.of(_relay);
    for (final envelope in relays) {
      _dropRelay(envelope.id);
    }
    for (final envelope in relays) {
      _flood(envelope);
    }
    for (final envelope in List<Envelope>.of(_outbox)) {
      _flood(envelope);
    }
  }

  void _rememberRelay(Envelope envelope, {bool notify = true}) {
    if (_outbox.any((item) => item.id == envelope.id)) {
      return;
    }
    if (_relay.any((item) => item.id == envelope.id)) {
      return;
    }
    _relay.add(envelope);
    if (notify) {
      onRelayAdded?.call(envelope);
    }
  }

  void _dropRelay(String id) {
    final before = _relay.length;
    _relay.removeWhere((item) => item.id == id);
    if (_relay.length != before) {
      onRelayRemoved?.call(id);
    }
  }

  void _removeOutbox(String id) {
    final before = _outbox.length;
    _outbox.removeWhere((item) => item.id == id);
    if (_outbox.length != before) {
      onOutboxRemoved?.call(id);
    }
  }

  void _markSeen(String id) {
    final added = _seen.add(id);
    if (added) {
      onSeen?.call(id);
    }
  }
}
