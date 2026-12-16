import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopline/permissions/mesh_permissions.dart';
import 'package:hopline/session/mesh_controller.dart';
import 'package:hopline/storage/memory_message_store.dart';
import 'package:hopline/transport/sim_network.dart';
import 'package:hopline/ui/hopline_app.dart';
import 'package:hopline/ui/hopline_mark.dart';
import 'package:material_ui/material_ui.dart';

/// Renders the real chats screen. Run with --update-goldens and
/// --dart-define=screenshots=true. Default `flutter test` skips it.
Future<void> loadScreenshotFonts() async {
  final sans = FontLoader('SourceSans3')
    ..addFont(rootBundle.load('assets/fonts/SourceSans3.ttf'));
  final display = FontLoader('Fraunces')
    ..addFont(rootBundle.load('assets/fonts/Fraunces.ttf'));
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await sans.load();
  await display.load();
  await icons.load();
}

void main() {
  const enabled = bool.fromEnvironment('screenshots');

  setUpAll(() async {
    if (enabled) {
      await loadScreenshotFonts();
    }
  });

  testWidgets('phone chats', (tester) async {
    final ada = await _ready();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpApp(tester, ada);
    await expectLater(
      find.byType(HoplineApp),
      matchesGoldenFile('../../docs/media/phone.png'),
    );
  }, skip: !enabled);

  testWidgets('desktop chats', (tester) async {
    final ada = await _ready();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpApp(tester, ada);
    await expectLater(
      find.byType(HoplineApp),
      matchesGoldenFile('../../docs/media/desktop.png'),
    );
  }, skip: !enabled);

  testWidgets('frame onboarding', (tester) async {
    final network = SimNetwork();
    final ada = _controller(network);
    await ada.bootstrap();
    await _shot(tester, ada, const Size(390, 844), '../../docs/media/frame-01.png');
  }, skip: !enabled);

  testWidgets('frame chats', (tester) async {
    final ada = await _ready();
    await _shot(tester, ada, const Size(390, 844), '../../docs/media/frame-02.png');
  }, skip: !enabled);

  testWidgets('frame mesh', (tester) async {
    final ada = await _ready();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpApp(tester, ada);
    await tester.tap(find.byKey(const Key('nav-mesh')));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(HoplineApp),
      matchesGoldenFile('../../docs/media/frame-03.png'),
    );
  }, skip: !enabled);
}

Future<void> _shot(
  WidgetTester tester,
  MeshController controller,
  Size size,
  String file,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await _pumpApp(tester, controller);
  await expectLater(find.byType(HoplineApp), matchesGoldenFile(file));
}

Future<void> _pumpApp(WidgetTester tester, MeshController controller) async {
  await tester.pumpWidget(HoplineApp(controller: controller));
  final logo = find.descendant(
    of: find.byType(HoplineMark),
    matching: find.byType(Image),
  );
  final image = tester.widget<Image>(logo);
  await tester.runAsync(
    () => precacheImage(image.image, tester.element(logo)),
  );
  await tester.pumpAndSettle();
  expect(tester.widget<RawImage>(find.descendant(
    of: logo,
    matching: find.byType(RawImage),
  )).image, isNotNull);
}

Future<MeshController> _ready() async {
  final network = SimNetwork();
  final ada = _controller(network);
  await ada.bootstrap();
  expect(await ada.onboard('Ada'), isNull);
  final bea = _controller(network);
  await bea.bootstrap();
  expect(await bea.onboard('Bea'), isNull);
  network.link(ada.identity!.deviceId, bea.identity!.deviceId);
  for (var round = 0; round < 12; round++) {
    await ada.settle();
    await bea.settle();
  }
  expect(await ada.sendText('broadcast', 'Lab door is open'), isNull);
  for (var round = 0; round < 4; round++) {
    await ada.settle();
    await bea.settle();
  }
  return ada;
}

MeshController _controller(SimNetwork network) {
  return MeshController(
    store: MemoryMessageStore(),
    transportBuilder: (id, name) => network.open(id),
    permissions: const AllowPermissions(),
  );
}
