import 'dart:async';

import 'package:camera_scanner_kit/camera_scanner_kit.dart';
// The point of this file: the host app may still be on the old library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as old;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// A camera that starts instantly and emits whatever [scan] is given.
class _FakeCamera extends MobileScannerPlatform {
  final _barcodes = StreamController<BarcodeCapture?>.broadcast();

  void scan(String value) => _barcodes.add(
    BarcodeCapture(barcodes: [Barcode(rawValue: value)]),
  );

  @override
  Stream<BarcodeCapture?> get barcodesStream => _barcodes.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async =>
      const MobileScannerViewAttributes(
        cameraDirection: CameraFacing.back,
        currentTorchMode: TorchState.off,
        size: Size(1080, 1920),
      );

  @override
  Future<void> stop() async {}

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> dispose() async {}
}

typedef _Host = Widget Function(Widget home);

final Map<String, _Host> _hosts = {
  'flutter/material MaterialApp': (home) => old.MaterialApp(home: home),
  'material_ui MaterialApp': (home) => MaterialApp(home: home),
};

/// One of the package's two ways into the sheet.
class _Entry {
  const _Entry({
    required this.launch,
    required this.listButton,
    required this.title,
    required this.screen,
  });

  final void Function(BuildContext context) launch;
  final Finder Function() listButton;
  final String title;
  final Type screen;
}

final Map<String, _Entry> _entries = {
  'camera list screen': _Entry(
    launch: (context) => unawaited(
      scanBarcodeBatch(
        context,
        enableSoundAndVibration: false,
        sameItemCooldownMs: 0,
      ),
    ),
    listButton: () => find.byIcon(Icons.list),
    title: 'Scanned Items',
    screen: ScannerScreen,
  ),
  'POS screen': _Entry(
    launch: (context) => showPosBarcodeScanner(
      context,
      enableSoundAndVibration: false,
      sameItemCooldownMs: 0,
      onScan: (_, _) {},
    ),
    // The badge shows the running total.
    listButton: () => find.descendant(
      of: find.byType(ScaleTransition),
      matching: find.byType(Text),
    ),
    title: 'Scanned Barcodes',
    screen: PosBarcodeScannerScreen,
  ),
};

void main() {
  late MobileScannerPlatform realPlatform;
  late _FakeCamera camera;

  setUp(() {
    realPlatform = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = camera = _FakeCamera();
  });

  tearDown(() => MobileScannerPlatform.instance = realPlatform);

  final sheet = find.byType(DraggableScrollableSheet);

  for (final MapEntry(key: hostName, value: host) in _hosts.entries) {
    for (final MapEntry(key: entryName, value: entry) in _entries.entries) {
      group('$entryName under a $hostName', () {
        Finder title(int count) => find.text('${entry.title} ($count)');

        Future<void> openSheet(WidgetTester tester, {int items = 2}) async {
          await tester.pumpWidget(
            host(
              Builder(
                builder: (context) => GestureDetector(
                  onTap: () => entry.launch(context),
                  child: const Text('launch'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('launch'));
          await tester.pumpAndSettle();
          for (var i = 0; i < items; i++) {
            camera.scan('item-$i');
            await tester.pump();
          }
          await tester.pumpAndSettle();
          await tester.tap(entry.listButton());
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(sheet, findsOneWidget);
          expect(title(items), findsOneWidget);
        }

        /// The sheet is gone and, just as important, the scanner is not.
        void expectOnlySheetClosed(WidgetTester tester) {
          expect(tester.takeException(), isNull);
          expect(sheet, findsNothing);
          expect(find.byType(entry.screen), findsOneWidget);
        }

        testWidgets('shows the scanned items at half height', (tester) async {
          await openSheet(tester);

          expect(find.text('item-0'), findsOneWidget);
          expect(find.text('item-1'), findsOneWidget);
          final screen = tester.getSize(find.byType(entry.screen));
          final rect = tester.getRect(
            find.ancestor(of: title(2), matching: find.byType(Material)).first,
          );
          expect(rect.bottom, screen.height);
          expect(rect.height, moreOrLessEquals(screen.height * 0.5));
        });

        testWidgets('shows the empty state', (tester) async {
          await openSheet(tester, items: 0);

          expect(find.text('No items scanned yet.'), findsOneWidget);
        });

        testWidgets('closes with the close button', (tester) async {
          await openSheet(tester);
          await tester.tap(
            find.descendant(of: sheet, matching: find.byIcon(Icons.close)),
          );
          await tester.pumpAndSettle();

          expectOnlySheetClosed(tester);
        });

        testWidgets('closes with system back', (tester) async {
          await openSheet(tester);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();

          expectOnlySheetClosed(tester);
        });

        testWidgets('closes on a tap outside, not inside', (tester) async {
          await openSheet(tester);
          await tester.tap(title(2));
          await tester.pumpAndSettle();
          expect(sheet, findsOneWidget);

          await tester.tapAt(const Offset(400, 100));
          await tester.pumpAndSettle();

          expectOnlySheetClosed(tester);
        });

        testWidgets('closes when its header is flung down', (tester) async {
          await openSheet(tester);
          await tester.fling(title(2), const Offset(0, 100), 1500);
          await tester.pumpAndSettle();

          expectOnlySheetClosed(tester);
        });

        testWidgets('a short header drag springs back', (tester) async {
          await openSheet(tester);
          final before = tester.getTopLeft(title(2));
          await tester.timedDrag(
            title(2),
            const Offset(0, 80),
            const Duration(seconds: 1),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(tester.getTopLeft(title(2)), before);
        });

        testWidgets('closes when the list is dragged to the minimum size', (
          tester,
        ) async {
          await openSheet(tester);
          await tester.timedDrag(
            find.text('item-0'),
            const Offset(0, 250),
            const Duration(seconds: 1),
          );
          await tester.pumpAndSettle();

          expectOnlySheetClosed(tester);
        });

        testWidgets('grows to 90% and scrolls a long list', (tester) async {
          await openSheet(tester, items: 40);
          await tester.timedDrag(
            find.text('item-1'),
            const Offset(0, -400),
            const Duration(seconds: 1),
          );
          await tester.pumpAndSettle();

          final screen = tester.getSize(find.byType(entry.screen));
          final rect = tester.getRect(
            find.ancestor(of: title(40), matching: find.byType(Material)).first,
          );
          expect(rect.height, moreOrLessEquals(screen.height * 0.9));

          await tester.scrollUntilVisible(
            find.text('item-39'),
            200,
            scrollable: find.descendant(
              of: sheet,
              matching: find.byType(Scrollable),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.text('item-39'), findsOneWidget);
        });

        testWidgets('labels the barrier above the sheet', (tester) async {
          final semantics = tester.ensureSemantics();
          await openSheet(tester);

          final barrier = tester.getSemantics(find.bySemanticsLabel('Scrim'));
          expect(
            barrier,
            isSemantics(
              label: 'Scrim',
              hasTapAction: true,
              hasDismissAction: true,
            ),
          );
          expect(barrier.rect.bottom, lessThanOrEqualTo(300));
          semantics.dispose();
        });
      });
    }
  }
}
