import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';

/// Returns scanned text via [Navigator.pop].
class QrScanPage extends StatelessWidget {
  const QrScanPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (isDesktopHost) return const _QrPastePage();
    return const _QrScanCameraPage();
  }
}

class _QrPastePage extends StatefulWidget {
  const _QrPastePage();

  @override
  State<_QrPastePage> createState() => _QrPastePageState();
}

class _QrPastePageState extends State<_QrPastePage> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStateScope.of(context).t;
    return Scaffold(
      appBar: chromeAppBar(context, title: t.importLink),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.pasteUrlHint),
            const SizedBox(height: 16),
            TextField(
              controller: _text,
              autofocus: true,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: t.subscriptionUrl,
                suffixIcon: IconButton(
                  tooltip: t.importLink,
                  icon: const Icon(Icons.content_paste_rounded),
                  onPressed: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    if (data?.text != null) _text.text = data!.text!.trim();
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                final v = _text.text.trim();
                if (v.isEmpty) return;
                Navigator.pop(context, v);
              },
              child: Text(t.add),
            ),
          ],
        ),
      ),
    );
  }
}

class _QrScanCameraPage extends StatefulWidget {
  const _QrScanCameraPage();

  @override
  State<_QrScanCameraPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<_QrScanCameraPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  var _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;
      _handled = true;
      Navigator.pop(context, raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStateScope.of(context).t;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(t.qrScanTitle),
        actions: [
          IconButton(
            tooltip: t.qrTorch,
            icon: const Icon(Icons.flash_on_rounded),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Positioned(
            left: 24,
            right: 24,
            bottom: 32 + MediaQuery.paddingOf(context).bottom,
            child: Text(
              t.qrHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.white,
                shadows: const [Shadow(blurRadius: 8, color: Colors.black87)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
