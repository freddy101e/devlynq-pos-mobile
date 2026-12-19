import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import 'settings_screen.dart' show downloadAppUpdate;

/// Downloads the store's newer APK inside the app, with a progress bar, then
/// hands it to Android's installer ("Do you want to update this app?").
Future<void> installAppUpdate(BuildContext context, LatestApp latest) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _InstallDialog(latest: latest),
  );
}

/// The native side: `AppUpdateBridge.kt`.
class AppInstaller {
  static const _channel = MethodChannel('devlynq_pos/updates');

  /// The versionName Android has for the installed APK.
  static Future<String?> installedVersion() => _channel.invokeMethod<String>('installedVersion');
  static Future<String> updatesDir() async => (await _channel.invokeMethod<String>('updatesDir'))!;
  static Future<bool> canInstall() async => (await _channel.invokeMethod<bool>('canInstall')) ?? false;
  static Future<void> openInstallSettings() => _channel.invokeMethod('openInstallSettings');
  static Future<void> install(String path) => _channel.invokeMethod('install', {'path': path});
}

enum _Step { downloading, needsPermission, installing, failed }

class _InstallDialog extends StatefulWidget {
  const _InstallDialog({required this.latest});

  final LatestApp latest;

  @override
  State<_InstallDialog> createState() => _InstallDialogState();
}

class _InstallDialogState extends State<_InstallDialog> {
  final _cancel = CancelToken();
  late final AppLifecycleListener _lifecycle;
  _Step _step = _Step.downloading;
  int _received = 0;
  int _total = 0;
  String? _path;
  String? _error;

  LatestApp get latest => widget.latest;

  @override
  void initState() {
    super.initState();
    _total = latest.size;
    // Back from Android's "install unknown apps" page, or from the installer.
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_step == _Step.needsPermission) _install();
    });
    _download();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (!_cancel.isCancelled) _cancel.cancel();
    super.dispose();
  }

  Future<void> _download() async {
    setState(() {
      _step = _Step.downloading;
      _received = 0;
      _error = null;
    });
    try {
      final dir = await AppInstaller.updatesDir();
      final path = '$dir/DevLynq-POS-${latest.version}.apk';
      // Android restarts the app when the user allows installs, so a finished
      // download of this version is kept and used again.
      final done = File(path);
      if (done.existsSync() && (latest.size <= 0 || done.lengthSync() == latest.size)) {
        _path = path;
        await _install();
        return;
      }
      // Only the newest download is kept.
      for (final old in Directory(dir).listSync().whereType<File>()) {
        old.deleteSync();
      }
      final partial = '$path.part';
      await Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), headers: devHeaders)).download(
        devUrl(latest.downloadUrl),
        partial,
        cancelToken: _cancel,
        onReceiveProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            if (total > 0) _total = total;
          });
        },
      );
      final size = File(partial).lengthSync();
      if (latest.size > 0 && size != latest.size) {
        File(partial).deleteSync();
        throw ApiException('The download did not finish. Try again.');
      }
      File(partial).renameSync(path);
      _path = path;
      await _install();
    } catch (error) {
      if (_cancel.isCancelled || !mounted) return;
      setState(() {
        _step = _Step.failed;
        _error = ApiException.from(error).message;
      });
    }
  }

  Future<void> _install() async {
    final path = _path;
    if (path == null || !mounted) return;
    try {
      if (!await AppInstaller.canInstall()) {
        if (mounted) setState(() => _step = _Step.needsPermission);
        return;
      }
      if (mounted) setState(() => _step = _Step.installing);
      await AppInstaller.install(path);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _step = _Step.failed;
          _error = error.message ?? 'Android could not open the installer.';
        });
      }
    }
  }

  void _close() {
    if (!_cancel.isCancelled) _cancel.cancel();
    Navigator.of(context).pop();
  }

  static String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final fraction = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;

    final Widget body;
    final List<Widget> actions;
    switch (_step) {
      case _Step.downloading:
        body = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: fraction, minHeight: 8),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _total > 0 ? '${_mb(_received)} of ${_mb(_total)} MB' : '${_mb(_received)} MB',
                    style: TextStyle(color: pos.muted),
                  ),
                ),
                if (fraction != null) Text('${(fraction * 100).floor()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 12),
            Text('Keep the app open until it finishes.', style: TextStyle(color: pos.muted, fontSize: 13)),
          ],
        );
        actions = [TextButton(onPressed: _close, child: const Text('Cancel'))];
      case _Step.needsPermission:
        body = const Text(
          'Android needs your OK once: on the next page, turn on "Allow from this source" for DevLynq POS. '
          'Android then restarts the app: tap Update again and it installs right away, without downloading again.',
        );
        actions = [
          TextButton(onPressed: _close, child: const Text('Not now')),
          FilledButton(onPressed: AppInstaller.openInstallSettings, child: const Text('Open settings')),
        ];
      case _Step.installing:
        body = Text(
          'Version ${latest.version} is downloaded. Android now asks "Do you want to update this app?": tap Update. '
          'Your store and sign-in stay as they are.',
        );
        actions = [
          TextButton(onPressed: _close, child: const Text('Close')),
          FilledButton(onPressed: _install, child: const Text('Install again')),
        ];
      case _Step.failed:
        body = Text(_error ?? 'The update could not be downloaded.', style: TextStyle(color: pos.danger));
        actions = [
          TextButton(
            onPressed: () {
              _close();
              downloadAppUpdate(context, latest);
            },
            child: const Text('Use the browser'),
          ),
          FilledButton(onPressed: _download, child: const Text('Try again')),
        ];
    }

    return PopScope(
      canPop: false,
      child: AlertDialog(
        icon: Icon(_step == _Step.failed ? Icons.error_outline : Icons.system_update),
        title: Text(switch (_step) {
          _Step.downloading => 'Downloading ${latest.version}',
          _Step.needsPermission => 'Allow updates',
          _Step.installing => 'Ready to install',
          _Step.failed => 'Update failed',
        }),
        content: body,
        actions: actions,
      ),
    );
  }
}
