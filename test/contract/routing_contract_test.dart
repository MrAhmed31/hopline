import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopline/domain/envelope.dart';
import 'package:hopline/routing/mesh_router.dart';
import 'package:hopline/transport/mesh_transport.dart';
import 'package:hopline/transport/sim_network.dart';

void main() {
  test('five-node line delivers a unicast', () {
    final lab = _Lab(const ['A', 'B', 'C', 'D', 'E']);
    lab.line();
    final origin = lab.node('A');
    final dest = lab.node('E');
    origin.router.originate(
      _dm(id: 'm1', from: 'A', to: 'E', ttl: 6),
      awaitAck: true,
    );

    expect(dest.delivered.where((e) => e.kind == MessageKind.dm), hasLength(1));
    final message = dest.delivered.firstWhere((e) => e.kind == MessageKind.dm);
    expect(message.hops, 4);
    expect(message.path, ['A', 'B', 'C', 'D', 'E']);
    expect(utf8.decode(message.payload), 'hello');
    expect(origin.router.outbox, hasLength(1));
  });

  test('ttl 3 on a four-link line stops before the far end', () {
    final lab = _Lab(const ['A', 'B', 'C', 'D', 'E']);
    lab.line();
    lab.node('A').router.originate(_dm(id: 'short', from: 'A', to: 'E', ttl: 3));
    expect(lab.node('E').delivered, isEmpty);
    expect(
      lab.node('D').delivered.where((e) => e.kind == MessageKind.dm),
      isEmpty,
    );
  });

  test('ttl 4 on a four-link line arrives', () {
    final lab = _Lab(const ['A', 'B', 'C', 'D', 'E']);
    lab.line();
    lab.node('A').router.originate(_dm(id: 'just', from: 'A', to: 'E', ttl: 4));
    expect(lab.node('E').delivered.where((e) => e.id == 'just'), hasLength(1));
  });

  test('a broadcast on five nodes is delivered once each, except the sender', () {
    final lab = _Lab(const ['A', 'B', 'C', 'D', 'E']);
    lab.line();
    lab.node('C').router.originate(
      _broadcast(id: 'b1', from: 'C'),
    );
    for (final name in ['A', 'B', 'D', 'E']) {
      expect(
        lab.node(name).delivered.where((e) => e.id == 'b1'),
        hasLength(1),
        reason: name,
      );
    }
    expect(lab.node('C').delivered.where((e) => e.id == 'b1'), isEmpty);
  });

  test('a triangle delivers a broadcast once', () {
    final lab = _Lab(const ['A', 'B', 'C']);
    final net = lab.network;
    net.link('A', 'B');
    net.link('B', 'C');
    net.link('C', 'A');
    lab.node('A').router.originate(_broadcast(id: 'loop', from: 'A'));
    expect(lab.node('B').delivered.where((e) => e.id == 'loop'), hasLength(1));
    expect(lab.node('C').delivered.where((e) => e.id == 'loop'), hasLength(1));
  });

  test('a relay floods a broadcast only once when two paths reach it', () {
    final lab = _Lab(const ['A', 'B', 'C', 'D', 'E']);
    final net = lab.network;
    net.link('A', 'B');
    net.link('A', 'C');
    net.link('B', 'D');
    net.link('C', 'D');
    net.link('D', 'E');
    var forwardsFromD = 0;
    net.dropOnce = (bytes) {
      final envelope = Envelope.decode(bytes);
      if (envelope.path.last == 'D') {
        forwardsFromD += 1;
      }
      return false;
    };

    lab.node('A').router.originate(_broadcast(id: 'two-paths', from: 'A'));

    // D's first flood goes to E and to the branch it did not arrive from.
    expect(forwardsFromD, 2);
    expect(lab.node('E').delivered, hasLength(1));
  });

  test('a cleartext ack does not clear the outbox', () {
    final lab = _Lab(const ['A', 'B']);
    lab.network.link('A', 'B');
    final origin = lab.node('A');
    origin.router.originate(
      _dm(id: 'm2', from: 'A', to: 'B', ttl: 2),
      awaitAck: true,
    );
    lab.node('B').router.originate(
      Envelope(
        id: 'ack-clear',
        originId: 'B',
        destinationId: 'A',
        ttl: 2,
        hops: 0,
        path: const ['B'],
        kind: MessageKind.ack,
        payload: Uint8List(0),
        ackFor: 'm2',
      ),
    );
    expect(origin.router.outbox, hasLength(1));
    origin.router.acceptAck('m2');
    expect(origin.router.outbox, isEmpty);
  });

  test('an isolated relay forwards after the next phone appears', () {
    final lab = _Lab(const ['A', 'B', 'C', 'D', 'E']);
    lab.network.link('A', 'B');
    lab.node('A').router.originate(_dm(id: 'later', from: 'A', to: 'E', ttl: 6));
    expect(lab.node('E').delivered, isEmpty);
    expect(lab.node('B').router.relayQueue, isNotEmpty);

    lab.network.link('C', 'D');
    lab.network.link('D', 'E');
    lab.network.link('B', 'C');
    expect(lab.node('E').delivered.where((e) => e.id == 'later'), hasLength(1));
    expect(lab.node('E').delivered.firstWhere((e) => e.id == 'later').hops, 4);
  });

  test('an oversized envelope is refused', () {
    final lab = _Lab(const ['A', 'B']);
    lab.network.link('A', 'B');
    expect(
      () => lab.node('A').router.originate(
        _dm(id: 'big', from: 'A', to: 'B', ttl: 2, text: 'x' * 30000),
      ),
      throwsA(isA<MeshSendException>()),
    );
    expect(lab.node('B').delivered, isEmpty);
  });

  test('a preloaded seen id is not delivered again', () {
    final network = SimNetwork();
    final a = _Node(network, 'A');
    final b = _Node(network, 'B', seen: {'dup'});
    network.link('A', 'B');
    a.router.originate(_dm(id: 'dup', from: 'A', to: 'B', ttl: 2));
    expect(b.delivered.where((e) => e.kind == MessageKind.dm), isEmpty);
  });
}

class _Lab {
  _Lab(List<String> names) {
    for (final name in names) {
      nodes[name] = _Node(network, name);
    }
  }

  final network = SimNetwork();
  final nodes = <String, _Node>{};

  _Node node(String name) => nodes[name]!;

  void line() {
    final names = nodes.keys.toList();
    for (var i = 0; i < names.length - 1; i++) {
      network.link(names[i], names[i + 1]);
    }
  }
}

class _Node {
  _Node(this.network, this.id, {Set<String>? seen}) {
    transport = network.open(id);
    router = MeshRouter(
      localId: id,
      transport: transport,
      seen: seen,
      onDeliver: delivered.add,
    );
    router.start();
  }

  final SimNetwork network;
  final String id;
  late final InMemoryTransport transport;
  late final MeshRouter router;
  final List<Envelope> delivered = [];
}

Envelope _dm({
  required String id,
  required String from,
  required String to,
  required int ttl,
  String text = 'hello',
}) {
  return Envelope(
    id: id,
    originId: from,
    destinationId: to,
    ttl: ttl,
    hops: 0,
    path: [from],
    kind: MessageKind.dm,
    payload: Uint8List.fromList(utf8.encode(text)),
  );
}

Envelope _broadcast({required String id, required String from}) {
  return Envelope(
    id: id,
    originId: from,
    destinationId: null,
    ttl: 6,
    hops: 0,
    path: [from],
    kind: MessageKind.broadcast,
    payload: Uint8List.fromList(utf8.encode('all')),
  );
}
