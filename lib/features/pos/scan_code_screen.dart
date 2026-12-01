import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/theme.dart';
import '../../widgets/common.dart';

/// Full-screen camera that returns the first barcode or QR code it reads.
class ScanCodeScreen extends StatefulWidget {
  const ScanCodeScreen({super.key, required this.title});

  final String title;

  @override
  State<ScanCodeScreen> createState() => _ScanCodeScreenState();
}

class _ScanCodeScreenState extends State<ScanCodeScreen> {
  final _controller = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates);
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        shape: const Border(),
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Torch',
            color: Colors.white,
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_done) return;
              final value = capture.barcodes.map((b) => b.rawValue).whereType<String>().where((v) => v.isNotEmpty).firstOrNull;
              if (value == null) return;
              _done = true;
              Navigator.of(context).pop(value);
            },
            errorBuilder: (context, error) => const MessageView(
              icon: Icons.no_photography_outlined,
              title: 'The camera isn\'t available',
              body: 'Allow camera access for DevLynq POS, or type the code in the search instead.',
            ),
          ),
          Center(
            child: Container(
              width: 260,
              height: 170,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 2),
                borderRadius: BorderRadius.circular(pos.radius),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
