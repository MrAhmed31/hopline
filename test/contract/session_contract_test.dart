import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopline/domain/chat_message.dart';
import 'package:image/image.dart' as img;
import 'package:hopline/domain/envelope.dart';
import 'package:hopline/domain/peer.dart';
import 'package:hopline/permissions/mesh_permissions.dart';
import 'package:hopline/protocol/limits.dart';
import 'package:hopline/routing/mesh_router.dart';
import 'package:hopline/session/mesh_controller.dart';
import 'package:hopline/storage/memory_message_store.dart';
import 'package:hopline/transport/sim_network.dart';

void main() {
  test('two phones exchange a direct message and a broadcast', () async {
    final network = SimNetwork();
    final ada = await _phone(network, 'Ada');
    final bea = await _phone(network, 'Bea');
    network.link(ada.identity!.deviceId, bea.identity!.deviceId);
    await _quiet([ada, bea]);

    expect(ada.peers.single.link.name, 'direct');
    expect(bea.peers.single.displayName, 'Ada');

    final dm = ProtocolLimits.dmChat(bea.identity!.deviceId);
    expect(await ada.sendText(dm, 'on my way'), isNull);
    await _quiet([ada, bea]);
    expect(bea.messages.single.text, 'on my way');
    expect(ada.messages.single.status, 'delivered');

    final broadcastAcks = <Envelope>[];
    network.dropOnce = (bytes) {
      final envelope = Envelope.decode(bytes);
      if (envelope.kind == MessageKind.ack) {
        broadcastAcks.add(envelope);
      }
      return false;
    };
    expect(
      await ada.sendText(ProtocolLimits.broadcastChat, 'lab door'),
      isNull,
    );
    await _quiet([ada, bea]);
    expect(
      bea.messages.where((message) => message.text == 'lab door'),
      hasLength(1),
    );
    expect(broadcastAcks, isEmpty);
    expect(
      ada.messages.singleWhere((message) => message.text == 'lab door').status,
      'sent',
    );
  });

  test('a relay cannot read a unicast and can read a broadcast', () async {
    final network = SimNetwork();
    final ada = await _phone(network, 'Ada');
    final ray = await _phone(network, 'Ray');
    final bea = await _phone(network, 'Bea');
    network.link(ada.identity!.deviceId, ray.identity!.deviceId);
    network.link(ray.identity!.deviceId, bea.identity!.deviceId);
    await _quiet([ada, ray, bea]);

    final far = ada.peers.singleWhere(
      (peer) => peer.deviceId == bea.identity!.deviceId,
    );
    expect(far.link.name, 'relayed');
    expect(far.hops, greaterThan(1));

    expect(
      await ada.sendText(
        ProtocolLimits.dmChat(bea.identity!.deviceId),
        'secret',
      ),
      isNull,
    );
    await _quiet([ada, ray, bea]);
    expect(bea.messages.single.text, 'secret');
    expect(bea.messages.single.hopCount, 2);
    expect(ray.messages.where((message) => message.text == 'secret'), isEmpty);
    expect(ada.messages.single.status, 'delivered');

    expect(await ada.sendText(ProtocolLimits.broadcastChat, 'crowd'), isNull);
    await _quiet([ada, ray, bea]);
    expect(ray.messages.single.text, 'crowd');
    expect(
      bea.messages.where((message) => message.text == 'crowd'),
      hasLength(1),
    );
  });

  test('a broadcast waits for the channel key, then opens', () async {
    final network = SimNetwork();
    final ada = await _phone(network, 'Ada', autoWrap: false);
    final bea = await _phone(network, 'Bea');
    network.link(ada.identity!.deviceId, bea.identity!.deviceId);
    await _quiet([ada, bea]);

    expect(
      await ada.sendText(ProtocolLimits.broadcastChat, 'hold this'),
      isNull,
    );
    await _quiet([ada, bea]);
    expect(bea.messages.single.status, 'undecryptable');

    await ada.shareKeys();
    await _quiet([ada, bea]);
    expect(bea.messages.single.text, 'hold this');
    expect(bea.messages.single.status, 'received');
  });

  test('an offline unicast is delivered when the peer returns', () async {
    final network = SimNetwork();
    final ada = await _phone(network, 'Ada');
    final bea = await _phone(network, 'Bea');
    final adaId = ada.identity!.deviceId;
    final beaId = bea.identity!.deviceId;
    network.link(adaId, beaId);
    await _quiet([ada, bea]);
    network.unlink(adaId, beaId);
    await _quiet([ada, bea]);
    expect(ada.peers.single.link, PeerLink.lost);

    expect(await ada.sendText(ProtocolLimits.dmChat(beaId), 'queued'), isNull);
    expect(ada.messages.single.status, 'pending');
    expect(bea.messages, isEmpty);

    network.link(adaId, beaId);
    await _quiet([ada, bea]);
    expect(bea.messages.single.text, 'queued');
    expect(ada.messages.single.status, 'delivered');
  });

  test(
    'a multipart picture sends one authenticated ack after reassembly',
    () async {
      final network = SimNetwork();
      final ada = await _phone(network, 'Ada');
      final ray = await _phone(network, 'Ray');
      final bea = await _phone(network, 'Bea');
      final adaId = ada.identity!.deviceId;
      final rayId = ray.identity!.deviceId;
      final beaId = bea.identity!.deviceId;
      network.link(adaId, rayId);
      network.link(rayId, beaId);
      await _quiet([ada, ray, bea]);
      final source = img.Image(width: 320, height: 240);
      final random = Random(42);
      for (final pixel in source) {
        pixel.setRgb(random.nextInt(256), random.nextInt(256), random.nextInt(256));
      }
      Uint8List? finalChunk;
      network.dropOnce = (bytes) {
        final envelope = Envelope.decode(bytes);
        if (envelope.kind == MessageKind.image &&
            envelope.hops == 0 &&
            envelope.chunkIndex == envelope.chunkCount - 1) {
          finalChunk = bytes;
          return true;
        }
        return false;
      };
      final acks = <Envelope>[];
      final chunkSizes = <int>[];
      network.rewriteOnce = (bytes) {
        final envelope = Envelope.decode(bytes);
        if (envelope.hops == 0) {
          if (envelope.kind == MessageKind.ack) {
            acks.add(envelope);
          } else if (envelope.kind == MessageKind.image) {
            chunkSizes.add(envelope.payload.length);
          }
        }
        return null;
      };

      expect(
        await ada.sendImage(ProtocolLimits.dmChat(beaId), img.encodePng(source)),
        isNull,
      );
      await _quiet([ada, ray, bea]);
      expect(finalChunk, isNotNull);
      final pending = bea.messages.single;
      expect(pending.chunkDone, greaterThan(0));
      expect(pending.chunkDone, pending.chunkTotal - 1);
      expect(pending.imageBytes, isNull);
      expect(ada.messages.single.status, 'sent');
      expect(acks, isEmpty);

      network.deliver(adaId, rayId, finalChunk!);
      await _quiet([ada, ray, bea]);
      final received = bea.messages.where((message) => message.kind == 'image');
      expect(received, hasLength(1));
      expect(received.single.imageBytes, isNotNull);
      expect(received.single.status, 'received');
      expect(received.single.imageBytes, ada.messages.single.imageBytes);
      expect(chunkSizes.take(chunkSizes.length - 1), everyElement(12 * 1024));
      expect(chunkSizes.last, inInclusiveRange(1, 12 * 1024));
      expect(acks.single.ackFor, ada.messages.single.id);
      expect(acks.single.mac, isNotNull);
      expect(ada.messages.single.status, 'delivered');
      expect(ray.messages.where((message) => message.kind == 'image'), isEmpty);
    },
  );

  test('a lost ack is refreshed across a relay after plaintext is stored', () async {
    final network = SimNetwork();
    final adaStore = MemoryMessageStore();
    final beaStore = _RecordingStore();
    final ada = await _phone(network, 'Ada', store: adaStore);
    final ray = await _phone(network, 'Ray');
    final bea = await _phone(network, 'Bea', store: beaStore);
    final adaId = ada.identity!.deviceId;
    final rayId = ray.identity!.deviceId;
    final beaId = bea.identity!.deviceId;
    network.link(adaId, rayId);
    network.link(rayId, beaId);
    await _quiet([ada, ray, bea]);

    String? storedAtFirstAck;
    network.dropOnce = (bytes) {
      if (Envelope.decode(bytes).kind != MessageKind.ack) {
        return false;
      }
      storedAtFirstAck = beaStore.lastSaved?.text;
      return true;
    };
    expect(await ada.sendText(ProtocolLimits.dmChat(beaId), 'retry'), isNull);
    await _quiet([ada, ray, bea]);
    final messageId = ada.messages.single.id;
    expect(storedAtFirstAck, 'retry');
    expect(ada.messages.single.status, 'pending');
    expect(await adaStore.loadOutbox(), contains(messageId));

    network.unlink(adaId, rayId);
    network.link(adaId, rayId);
    await _quiet([ada, ray, bea]);
    expect(bea.messages.single.id, messageId);
    expect(ada.messages.single.status, 'delivered');
    expect(await adaStore.loadOutbox(), isEmpty);
  });

  test('invalid picture data and text over 2000 characters are refused', () async {
    final store = MemoryMessageStore();
    final ada = await _phone(SimNetwork(), 'Ada', store: store);
    const chat = ProtocolLimits.broadcastChat;
    expect(await ada.sendText(chat, 'x' * 2001), isNotNull);
    expect(await ada.sendImage(chat, Uint8List(0)), isNotNull);
    expect(await store.loadMessages(), isEmpty);
    expect(await store.loadOutbox(), isEmpty);
    expect(await ada.sendText(chat, 'x' * 2000), isNull);
  });

  test('a forged cleartext ack does not mark the message delivered', () async {
    final network = SimNetwork();
    final ada = await _phone(network, 'Ada');
    final bea = await _phone(network, 'Bea');
    final adaId = ada.identity!.deviceId;
    final beaId = bea.identity!.deviceId;
    final rogue = MeshRouter(
      localId: 'rogue',
      transport: network.open('rogue'),
      onDeliver: (_) {},
    );
    rogue.start();
    network.link(adaId, beaId);
    await _quiet([ada, bea]);
    network.unlink(adaId, beaId);
    await _quiet([ada, bea]);

    expect(await ada.sendText(ProtocolLimits.dmChat(beaId), 'secret'), isNull);
    final id = ada.messages.single.id;
    expect(ada.messages.single.status, 'pending');

    network.link('rogue', adaId);
    rogue.originate(
      Envelope(
        id: 'forged-ack',
        originId: beaId,
        destinationId: adaId,
        ttl: 4,
        hops: 0,
        path: const ['rogue'],
        kind: MessageKind.ack,
        payload: Uint8List(0),
        ackFor: id,
      ),
    );
    await _quiet([ada, bea]);
    expect(ada.messages.single.status, 'pending');
    expect(bea.messages, isEmpty);
  });

  test(
    'a damaged ciphertext is not acknowledged and a retry still delivers',
    () async {
      final network = SimNetwork();
      network.rewriteOnce = (bytes) {
        final envelope = Envelope.decode(bytes);
        if (envelope.kind != MessageKind.dm || envelope.payload.isEmpty) {
          return null;
        }
        final flipped = Uint8List.fromList(envelope.payload);
        flipped[0] ^= 0xff;
        return envelope.copyWith(payload: flipped).encode();
      };
      final ada = await _phone(network, 'Ada');
      final bea = await _phone(network, 'Bea');
      final adaId = ada.identity!.deviceId;
      final beaId = bea.identity!.deviceId;
      network.link(adaId, beaId);
      await _quiet([ada, bea]);

      expect(
        await ada.sendText(ProtocolLimits.dmChat(beaId), 'intact'),
        isNull,
      );
      await _quiet([ada, bea]);
      expect(ada.messages.single.status, 'pending');
      expect(bea.messages.single.status, 'undecryptable');

      network.unlink(adaId, beaId);
      network.link(adaId, beaId);
      await _quiet([ada, bea]);
      expect(bea.messages.single.text, 'intact');
      expect(bea.messages.single.status, 'received');
      expect(ada.messages.single.status, 'delivered');
    },
  );

  test('both phones share a safety number, and a rotated broadcast key still delivers', () async {
    final network = SimNetwork();
    final ada = await _phone(network, 'Ada');
    final beaStore = MemoryMessageStore();
    final bea = await _phone(network, 'Bea', store: beaStore);
    network.link(ada.identity!.deviceId, bea.identity!.deviceId);
    await _quiet([ada, bea]);

    final adaNumber = await ada.safetyNumberFor(bea.identity!.deviceId);
    final beaNumber = await bea.safetyNumberFor(ada.identity!.deviceId);
    expect(adaNumber, isNotNull);
    expect(adaNumber, beaNumber);

    expect(await ada.sendText(ProtocolLimits.broadcastChat, 'before'), isNull);
    await _quiet([ada, bea]);
    final adaId = ada.identity!.deviceId;
    final oldKey = (await beaStore.loadBroadcastKeys())[adaId];
    expect(oldKey, isNotNull);
    expect(await ada.rotateBroadcastKey(), isNull);
    await _quiet([ada, bea]);
    final newKey = (await beaStore.loadBroadcastKeys())[adaId];
    expect(newKey, ada.identity!.broadcastKey);
    expect(newKey, isNot(oldKey));
    expect(await ada.sendText(ProtocolLimits.broadcastChat, 'after'), isNull);
    await _quiet([ada, bea]);
    expect(bea.messages.map((message) => message.text), contains('before'));
    expect(bea.messages.map((message) => message.text), contains('after'));
  });
}

Future<MeshController> _phone(
  SimNetwork network,
  String name, {
  bool autoWrap = true,
  MemoryMessageStore? store,
}) async {
  final controller = MeshController(
    store: store ?? MemoryMessageStore(),
    transportBuilder: (id, displayName) => network.open(id),
    permissions: const AllowPermissions(),
    autoWrap: autoWrap,
  );
  await controller.bootstrap();
  expect(await controller.onboard(name), isNull);
  return controller;
}

class _RecordingStore extends MemoryMessageStore {
  ChatMessage? lastSaved;

  @override
  Future<void> updateMessage(ChatMessage message) async {
    await super.updateMessage(message);
    lastSaved = message;
  }
}

Future<void> _quiet(List<MeshController> nodes) async {
  for (var round = 0; round < 12; round++) {
    for (final node in nodes) {
      await node.settle();
    }
  }
}
