import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopline/permissions/mesh_permissions.dart';
import 'package:hopline/protocol/limits.dart';
import 'package:hopline/routing/walking_map.dart';
import 'package:hopline/session/mesh_controller.dart';
import 'package:hopline/storage/memory_message_store.dart';
import 'package:hopline/transport/sim_network.dart';
import 'package:hopline/ui/chat_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  testWidgets(
    'a confirmed pin reaches a peer and opens offline walking directions',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const location = Permission.locationWhenInUse;
      messenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => {location.value: PermissionStatus.granted.index},
      );
      var reads = 0;
      var stops = 0;
      messenger.setMockStreamHandler(
        const EventChannel('com.hopline/location'),
        MockStreamHandler.inline(
          onListen: (_, sink) {
            reads++;
            sink.success(
              reads == 1 ? [33.7138599, 73.0245564] : [33.7136523, 73.0256848],
            );
          },
          onCancel: (_) => stops++,
        ),
      );

      final network = SimNetwork();
      Future<MeshController> phone(String name) async {
        final controller = MeshController(
          store: MemoryMessageStore(),
          transportBuilder: (id, _) => network.open(id),
          permissions: const AllowPermissions(),
        );
        await controller.bootstrap();
        expect(await controller.onboard(name), isNull);
        return controller;
      }

      final sender = await phone('Ada');
      final recipient = await phone('Bea');
      final ada = sender.identity!.deviceId;
      final bea = recipient.identity!.deviceId;
      network.link(ada, bea);
      Future<void> settleMesh() async {
        for (var round = 0; round < 10; round++) {
          await sender.settle();
          await recipient.settle();
        }
      }

      await settleMesh();

      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            controller: sender,
            chatId: ProtocolLimits.dmChat(bea),
            title: 'Bea',
          ),
        ),
      );
      await tester.tap(find.byTooltip('Share location'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(reads, 1, reason: 'share starts GPS');
      expect(stops, 1, reason: 'share closes GPS after the first fix');
      expect(recipient.messages, isEmpty);
      expect(find.text('Share location with Bea?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Share location'));
      await settleMesh();
      await tester.pumpAndSettle();
      expect(recipient.messages.single.text, 'geo:33.713860,73.024556');
      expect(sender.messages.single.status, 'delivered');
      expect(stops, 1);

      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _MapAssets(File(WalkingMap.asset).readAsStringSync()),
          child: MaterialApp(
            home: ChatScreen(
              controller: recipient,
              chatId: ProtocolLimits.dmChat(ada),
              title: 'Ada',
            ),
          ),
        ),
      );
      await tester.tap(find.text('View location'));
      await tester.pumpAndSettle();
      expect(find.text('33.713860,73.024556'), findsOneWidget);
      await tester.tap(find.text('Start walking directions'));
      await tester.pumpAndSettle();
      expect(find.textContaining('end of the mapped route'), findsOneWidget);
      expect(sender.messages, hasLength(1));
      expect(recipient.messages, hasLength(1));
      await tester.tap(find.text('Stop directions'));
      await tester.pumpAndSettle();
      expect(stops, 2);
    },
  );
}

class _MapAssets extends CachingAssetBundle {
  _MapAssets(this.source);

  final String source;

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    return key == WalkingMap.asset
        ? source
        : rootBundle.loadString(key, cache: cache);
  }
}
