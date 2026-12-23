import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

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
      // The scanner's errorBuilder presents the manual-entry fallback.
      // Disposal/initialization races can also happen while navigating away.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!controller.value.hasCameraPermission || done) return;
    if (state == AppLifecycleState.resumed) {
      startCamera();
    } else {
      controller.stop();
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
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'The camera isn\'t available. Allow camera access in Settings, or type the number below.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Fit the whole barcode in the frame. We know few barcodes so far, so you may be asked for the ingredient list.',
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
