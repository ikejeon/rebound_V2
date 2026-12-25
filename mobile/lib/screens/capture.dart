import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../widgets.dart';

class BarcodeScreen extends StatefulWidget {
  const BarcodeScreen({super.key});
  @override
  State<BarcodeScreen> createState() => _BarcodeScreenState();
}

class _BarcodeScreenState extends State<BarcodeScreen>
    with WidgetsBindingObserver {
  final controller = MobileScannerController(
    autoStart: false,
    formats: [
      BarcodeFormat.ean8,
      BarcodeFormat.ean13,
      BarcodeFormat.upcA,
      BarcodeFormat.itf14,
    ],
  );
  final manual = TextEditingController();
  bool done = false;

  /// Whether the user left the app, and not only answered a question over it.
  bool left = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    startCamera();
  }

  Future<void> startCamera() async {
    try {
      await controller.start();
    } on MobileScannerException {
      // The text below the scanner presents the manual-entry fallback.
      // Disposal/initialization races can also happen while navigating away.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (done) return;
    final allowed = controller.value.hasCameraPermission;
    if (state == AppLifecycleState.resumed) {
      // After a refusal, the camera can have been allowed in Settings.
      if (allowed || left) startCamera();
      left = false;
    } else {
      left |= state == AppLifecycleState.paused;
      if (allowed) controller.stop();
    }
  }

  void accept(String value) {
    if (done || value.trim().isEmpty) return;
    done = true;
    controller.stop();
    Navigator.pop(context, value.trim());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    manual.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan a barcode')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SizedBox(
            height: 280,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: MobileScanner(
                controller: controller,
                onDetect: (capture) {
                  for (final barcode in capture.barcodes) {
                    final code = barcode.rawValue;
                    if (code != null) {
                      accept(code);
                      break;
                    }
                  }
                },
                errorBuilder: (context, error) => const Center(
                  child: Icon(Icons.no_photography_outlined, size: 48),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (context, camera, hint) => switch (camera
                .error
                ?.errorCode) {
              null => hint!,
              MobileScannerErrorCode.permissionDenied => const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ErrorText(
                    'Rebound isn\'t allowed to use your camera. Allow it in Settings, or type the number below.',
                  ),
                  SettingsButton(),
                ],
              ),
              _ => const ErrorText(
                'The camera isn\'t available. Type the number below.',
              ),
            },
            child: const Text(
              'Fit the whole barcode in the frame. We know few barcodes so far, so you may be asked for the ingredient list.',
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: manual,
            keyboardType: TextInputType.number,
            maxLength: 14,
            decoration: const InputDecoration(
              labelText: 'Or type the number',
              counterText: '',
            ),
            onSubmitted: accept,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => accept(manual.text),
            child: const Text('Look up'),
          ),
        ],
      ),
    ),
  );
}
