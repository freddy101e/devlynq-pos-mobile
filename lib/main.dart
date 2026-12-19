import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_state.dart';
import 'core/models.dart';
import 'core/theme.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/link/link_screen.dart';
import 'features/settings/app_update_install.dart';
import 'features/settings/settings_screen.dart' show canInstallAppUpdates;
import 'features/shell/home_shell.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (canInstallAppUpdates) {
    try {
      appVersion = await AppInstaller.installedVersion() ?? appVersion;
    } catch (_) {
      // Keep the built-in version.
    }
  }
  runApp(const ProviderScope(child: DevLynqApp()));
}

/// How the app picks light or dark: follow the store's setting, the phone, or a fixed one.
final appearanceProvider = NotifierProvider<AppearanceController, String>(AppearanceController.new);

class AppearanceController extends Notifier<String> {
  static const choices = {'store': 'Same as the store', 'system': 'Same as this device', 'light': 'Light', 'dark': 'Dark'};

  @override
  String build() {
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getString('appearance');
      if (saved != null && choices.containsKey(saved)) state = saved;
    });
    return 'store';
  }

  Future<void> set(String value) async {
    state = value;
    (await SharedPreferences.getInstance()).setString('appearance', value);
  }
}

class DevLynqApp extends ConsumerWidget {
  const DevLynqApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(appProvider.select((s) => s.store?.info));
    storeTimeFormat = info?.timeFormat;
    final appearance = ref.watch(appearanceProvider);
    final theme = info?.theme ?? const {};
    final radius = radiusFor(theme['corners']?.toString());
    final light = StorePalette.fromJson((theme['light'] as Map?)?.cast<String, dynamic>(), StorePalette.defaultLight);
    final dark = StorePalette.fromJson((theme['dark'] as Map?)?.cast<String, dynamic>(), StorePalette.defaultDark);
    final storeMode = theme['mode']?.toString();

    final mode = switch (appearance) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => switch (storeMode) {
          'dark' => ThemeMode.dark,
          'light' => ThemeMode.light,
          _ => ThemeMode.system,
        },
    };

    return MaterialApp(
      title: 'DevLynq POS',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(palette: light, brightness: Brightness.light, radius: radius),
      darkTheme: buildTheme(palette: dark, brightness: Brightness.dark, radius: radius),
      themeMode: mode,
      home: const RootGate(),
    );
  }
}

/// Shows the one screen that fits: link a store, sign in, or the app itself.
class RootGate extends ConsumerWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appProvider);
    final store = app.store;

    final Widget screen;
    if (!app.ready) {
      screen = const Scaffold(body: LoadingView());
    } else if (store == null) {
      screen = const LinkScreen();
    } else if (!versionAtLeast(appVersion, store.info.minAppVersion)) {
      screen = Scaffold(
        body: MessageView(
          icon: Icons.system_update_outlined,
          title: 'Update the app',
          body: '${store.info.name} needs a newer version of DevLynq POS. Update the app to keep using this store.',
        ),
      );
    } else if (!store.signedIn) {
      screen = const SignInScreen();
    } else if (app.session == null) {
      screen = Scaffold(
        body: app.notice == null
            ? const LoadingView(label: 'Opening the store…')
            : MessageView(
                icon: Icons.cloud_off_outlined,
                title: 'Can\'t reach ${store.info.name}',
                body: app.notice,
                action: 'Try again',
                onAction: () {
                  ref.read(appProvider.notifier).clearNotice();
                  ref.read(appProvider.notifier).refreshSession();
                },
              ),
      );
    } else {
      screen = const HomeShell();
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      child: KeyedSubtree(key: ValueKey(screen.runtimeType.toString() + (store?.address ?? '')), child: screen),
    );
  }
}
