import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:rebound_v2/screens/capture.dart';
import 'package:rebound_v2/theme.dart';

/// A camera that asks for permission each time it starts.
class _Camera extends MobileScannerPlatform {
  bool allowed = false;
  int asked = 0;

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    asked++;
    if (!allowed) {
      throw const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(100, 100),
    );
  }

  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const Text('camera');
  @override
  Future<void> stop() async {}
  @override
  Future<void> updateScanWindow(Rect? window) async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  late _Camera camera;
  setUp(() {
    final before = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = camera = _Camera();
    addTearDown(() => MobileScannerPlatform.instance = before);
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(375, 667),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(theme: reboundTheme(), home: const BarcodeScreen()),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pass(WidgetTester tester, List<AppLifecycleState> states) async {
    states.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
  }

  testWidgets('the scanner starts once the camera is allowed in Settings', (
    tester,
  ) async {
    await open(tester);
    expect(camera.asked, 1);
    expect(find.textContaining('isn\'t allowed to use your camera'), findsOne);

    // The phone's own question covers the app, but does not leave it.
    await pass(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(camera.asked, 1, reason: 'the person has just refused');

    camera.allowed = true;
    await pass(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(camera.asked, 2);
    expect(find.text('camera'), findsOne);
    expect(
      find.textContaining('isn\'t allowed to use your camera'),
      findsNothing,
    );
  });

  testWidgets(
    'a refused camera leads to the phone\'s settings',
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
    (tester) async {
      final calls = <String>[];
      for (final name in [
        'rebound/settings',
        'plugins.flutter.io/url_launcher',
      ]) {
        final channel = MethodChannel(name);
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          final arguments = call.arguments;
          calls.add(
            arguments is Map ? arguments['url'] as String : call.method,
          );
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      for (final textScale in [1.0, 2.0]) {
        await open(tester, textScale: textScale);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text('Open Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Settings'));
        await tester.pumpAndSettle();
      }
      final expected = defaultTargetPlatform == TargetPlatform.iOS
          ? 'app-settings:'
          : 'open';
      expect(calls, [expected, expected]);
    },
  );
}
