import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

/// First run (or "Link another store"): find the store by QR code or address,
/// show its name and logo, and link it once staff confirm.
class LinkScreen extends ConsumerStatefulWidget {
  const LinkScreen({super.key, this.pushed = false});

  final bool pushed;

  @override
  ConsumerState<LinkScreen> createState() => _LinkScreenState();
}

class _LinkScreenState extends ConsumerState<LinkScreen> {
  final _address = TextEditingController();
  bool _busy = false;
  String? _error;
  StoreInfo? _found;
  String? _foundAddress;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _lookUp(String input) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final info = await ref.read(appProvider.notifier).lookUp(input);
      setState(() {
        _found = info;
        _foundAddress = normaliseStoreUrl(input);
      });
    } catch (error) {
      setState(() => _error = ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScanScreen()));
    if (value == null || !mounted) return;
    _address.text = normaliseStoreUrl(value).replaceFirst(RegExp(r'^https?://'), '');
    await _lookUp(value);
  }

  Future<void> _confirm() async {
    final info = _found, address = _foundAddress;
    if (info == null || address == null) return;
    setState(() => _busy = true);
    await ref.read(appProvider.notifier).link(address, info);
    if (mounted && widget.pushed) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final text = Theme.of(context).textTheme;

    final dark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: widget.pushed ? AppBar(title: const Text('Link a store'), backgroundColor: Colors.transparent) : null,
      extendBodyBehindAppBar: widget.pushed,
      body: DecoratedBox(
        // A soft wash of the DevLynq blue behind the logo, fading into the page.
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.55],
            colors: [dark ? const Color(0xFF0F2742) : const Color(0xFFE3F1FF), pos.ground],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              // The logo takes the top of the screen; on short screens it shrinks and the page scrolls.
              final heroHeight = (box.maxHeight * 0.47).clamp(230.0, 440.0);
              return SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: heroHeight, child: _hero(pos, text, heroHeight)),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: _found == null ? _finder(pos, text) : _confirmation(pos, text),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _hero(Pos pos, TextTheme text, double height) {
    final logo = (height * 0.34).clamp(80.0, 132.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // The logo on a white tile, like the app icon: its light stroke needs white behind it.
        Container(
          width: logo,
          height: logo,
          padding: EdgeInsets.all(logo * 0.17),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(logo * 0.26),
            boxShadow: [BoxShadow(color: const Color(0xFF3B82F6).withValues(alpha: 0.18), blurRadius: 28, offset: const Offset(0, 12))],
          ),
          child: Image.asset('assets/branding/logo.png', fit: BoxFit.contain, semanticLabel: 'DevLynq'),
        ),
        SizedBox(height: logo * 0.26),
        Text('DevLynq POS', style: text.headlineSmall?.copyWith(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.1)),
        const SizedBox(height: 8),
        Text(
          'Sell, take payments and run your store from here.',
          textAlign: TextAlign.center,
          style: TextStyle(color: pos.muted, fontSize: 15),
        ),
      ],
    );
  }

  Widget _finder(Pos pos, TextTheme text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Link your store', style: text.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'On the store\'s website, open Settings → Mobile app. Scan the code there, or type the store\'s address.',
          style: TextStyle(color: pos.muted, height: 1.45),
        ),
        const SizedBox(height: 28),
        FilledButton.icon(onPressed: _busy ? null : _scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan the code')),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(child: Divider(color: pos.hairline)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('or type the address', style: TextStyle(color: pos.muted, fontSize: 13)),
            ),
            Expanded(child: Divider(color: pos.hairline)),
          ],
        ),
        const SizedBox(height: 22),
        TextField(
          controller: _address,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          onSubmitted: _busy ? null : _lookUp,
          decoration: InputDecoration(hintText: 'mystore.devlynq.com', prefixIcon: const Icon(Icons.language), errorText: _error, errorMaxLines: 3),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _busy ? null : () => _lookUp(_address.text),
          child: _busy ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: pos.muted)) : const Text('Find the store'),
        ),
      ],
    );
  }

  Widget _confirmation(Pos pos, TextTheme text) {
    final info = _found!;
    final address = (_foundAddress ?? info.url).replaceFirst(RegExp(r'^https?://'), '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Is this your store?', style: text.headlineSmall),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: pos.panel,
            border: Border.all(color: pos.hairline),
            borderRadius: BorderRadius.circular(pos.radius),
          ),
          child: Row(
            children: [
              StoreMark(name: info.name, logo: info.logo, size: 56),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(info.name, style: text.titleLarge),
                    const SizedBox(height: 4),
                    Text(address, style: TextStyle(color: pos.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (!info.mobileEnabled) ...[
          const SizedBox(height: 14),
          Text(
            'This store has turned off the mobile app. You can link it now; sign-in works once a manager turns it on.',
            style: TextStyle(color: pos.danger, height: 1.4),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(onPressed: _busy ? null : _confirm, child: const Text('Link this store')),
        const SizedBox(height: 8),
        TextButton(onPressed: _busy ? null : () => setState(() => _found = null), child: const Text('Not this store')),
      ],
    );
  }
}

class _ScanScreen extends StatefulWidget {
  const _ScanScreen();

  @override
  State<_ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<_ScanScreen> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Scan the store\'s code'), shape: const Border()),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            onDetect: (capture) {
              if (_done) return;
              for (final code in capture.barcodes) {
                final value = code.rawValue ?? '';
                if (value.startsWith('devlynq://') || value.startsWith('http')) {
                  _done = true;
                  Navigator.of(context).pop(value);
                  return;
                }
              }
            },
            errorBuilder: (context, error) => MessageView(
              icon: Icons.no_photography_outlined,
              title: 'The camera isn\'t available',
              body: 'Allow camera access for DevLynq POS, or go back and type the store\'s address.',
            ),
          ),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 2),
                borderRadius: BorderRadius.circular(pos.radius),
              ),
            ),
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 48,
            child: Text(
              'Point the camera at the code in Settings → Mobile app.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
