import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../link/link_screen.dart';
import '../settings/stores_sheet.dart';

/// Sign in to the linked store with the same username and password as the website.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _device = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final store = ref.read(appProvider).store;
    _username.text = store?.username ?? '';
    SharedPreferences.getInstance().then((prefs) {
      _device.text = prefs.getString('device_name') ?? _defaultDeviceName();
    });
  }

  String _defaultDeviceName() => switch (defaultTargetPlatform) {
        TargetPlatform.android => 'Android device',
        TargetPlatform.iOS => 'iPhone or iPad',
        _ => kIsWeb ? 'Browser' : 'Device',
      };

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _device.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your username and password.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      (await SharedPreferences.getInstance()).setString('device_name', _device.text.trim());
      await ref.read(appProvider.notifier).signIn(username: _username.text, password: _password.text, device: _device.text);
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final text = Theme.of(context).textTheme;
    final app = ref.watch(appProvider);
    final store = app.store!;
    final notice = app.notice;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: StoreMark(name: store.info.name, logo: store.info.logo, size: 64)),
                    const SizedBox(height: 18),
                    Text(store.info.name, textAlign: TextAlign.center, style: text.headlineSmall),
                    const SizedBox(height: 6),
                    Text('Sign in with your store username and password.', textAlign: TextAlign.center, style: TextStyle(color: pos.muted)),
                    if (notice != null) ...[
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: pos.tint, borderRadius: BorderRadius.circular(pos.radiusSm)),
                        child: Text(notice, style: TextStyle(color: pos.ink)),
                      ),
                    ],
                    const SizedBox(height: 28),
                    TextField(
                      controller: _username,
                      autofillHints: const [AutofillHints.username],
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: _hidden,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _busy ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _hidden ? 'Show password' : 'Hide password',
                          icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _hidden = !_hidden),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _device,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Name of this device',
                        helperText: 'Managers see this name in Settings → Mobile app.',
                        prefixIcon: Icon(Icons.phone_android_outlined),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!, style: TextStyle(color: pos.danger, height: 1.4)),
                    ],
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: pos.accentInk))
                          : const Text('Sign in'),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () {
                        if (app.stores.length > 1) {
                          showStoresSheet(context);
                        } else {
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LinkScreen(pushed: true)));
                        }
                      },
                      child: Text(app.stores.length > 1 ? 'Switch store' : 'Use another store'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
