import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../link/link_screen.dart';

/// The stores linked on this device, to switch between them or link another.
Future<void> showStoresSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _StoresSheet(),
  );
}

class _StoresSheet extends ConsumerWidget {
  const _StoresSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final app = ref.watch(appProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text('Stores on this device', style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final store in app.stores)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: StoreMark(name: store.info.name, logo: store.info.logo, size: 40),
                title: Text(store.info.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  store.signedIn ? 'Signed in as ${store.username}' : 'Signed out',
                  style: TextStyle(color: pos.muted),
                ),
                trailing: store.address == app.current ? Icon(Icons.check_circle, color: pos.accent) : null,
                onTap: () {
                  Navigator.of(context).pop();
                  if (store.address != app.current) ref.read(appProvider.notifier).select(store.address);
                },
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LinkScreen(pushed: true)));
              },
              icon: const Icon(Icons.add),
              label: const Text('Link another store'),
            ),
          ],
        ),
      ),
    );
  }
}
