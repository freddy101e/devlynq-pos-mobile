import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'models.dart';

/// The installed version. On Android `main()` replaces it with the version
/// Android reports for the installed APK, so the update check never disagrees
/// with what is really installed; this value is the fallback (web, tests).
/// Keep it equal to `pubspec.yaml`.
String appVersion = '1.0.12';

@immutable
class AppState {
  const AppState({
    this.ready = false,
    this.stores = const [],
    this.current,
    this.session,
    this.notice,
  });

  final bool ready;
  final List<LinkedStore> stores;
  final String? current;
  final Session? session;

  /// A one-time message for the next screen, e.g. "You were signed out".
  final String? notice;

  LinkedStore? get store {
    for (final s in stores) {
      if (s.address == current) return s;
    }
    return null;
  }

  AppState copyWith({
    bool? ready,
    List<LinkedStore>? stores,
    String? current,
    Session? session,
    String? notice,
    bool clearCurrent = false,
    bool clearSession = false,
    bool clearNotice = false,
  }) =>
      AppState(
        ready: ready ?? this.ready,
        stores: stores ?? this.stores,
        current: clearCurrent ? null : (current ?? this.current),
        session: clearSession ? null : (session ?? this.session),
        notice: clearNotice ? null : (notice ?? this.notice),
      );
}

final appProvider = NotifierProvider<AppController, AppState>(AppController.new);

/// The API of the store this device is using right now, signed in when possible.
final apiProvider = Provider<Api>((ref) {
  final (address, token) = ref.watch(appProvider.select((state) => (state.store?.address, state.store?.token)));
  if (address == null) throw StateError('No store linked');
  return Api(
    address,
    token: token,
    onSignedOut: () => ref.read(appProvider.notifier).signedOutByStore(),
  );
});

/// Goes up whenever this device changes orders (a sale, a hold, a payment, a
/// void), so Today, Orders and Open orders reload by themselves.
final salesVersionProvider = NotifierProvider<SalesVersion, int>(SalesVersion.new);

class SalesVersion extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// The store's currency, for every price on screen.
final currencyProvider = Provider<Currency>((ref) => ref.watch(appProvider.select((s) => s.store?.info.currency)) ?? const Currency());

class AppController extends Notifier<AppState> {
  static const _storage = FlutterSecureStorage();
  static const _storesKey = 'devlynq.stores';
  static const _currentKey = 'devlynq.current';

  @override
  AppState build() {
    Future.microtask(_load);
    return const AppState();
  }

  Future<void> _load() async {
    var stores = <LinkedStore>[];
    String? current;
    try {
      final raw = await _storage.read(key: _storesKey);
      if (raw != null) {
        stores = [for (final s in jsonDecode(raw) as List) LinkedStore.fromJson(Map<String, dynamic>.from(s as Map))];
      }
      current = await _storage.read(key: _currentKey);
    } catch (_) {
      // A damaged store list is treated as empty; staff link the store again.
    }
    // Development only: a build made with --dart-define=PREVIEW_STORE=... and
    // PREVIEW_TOKEN=... starts linked and signed in (used for browser previews).
    const previewStore = String.fromEnvironment('PREVIEW_STORE');
    const previewToken = String.fromEnvironment('PREVIEW_TOKEN');
    if (previewStore.isNotEmpty && previewToken.isNotEmpty && stores.isEmpty) {
      stores = [LinkedStore(address: previewStore, info: StoreInfo(url: previewStore, name: 'Store'), token: previewToken, username: 'preview')];
      current = previewStore;
    }
    if (current == null || !stores.any((s) => s.address == current)) {
      current = stores.isEmpty ? null : stores.first.address;
    }
    state = AppState(ready: true, stores: stores, current: current);
    if (state.store?.signedIn ?? false) await refreshSession();
    if (state.store != null) _refreshInfo();
  }

  Future<void> _save() async {
    await _storage.write(key: _storesKey, value: jsonEncode([for (final s in state.stores) s.toJson()]));
    if (state.current == null) {
      await _storage.delete(key: _currentKey);
    } else {
      await _storage.write(key: _currentKey, value: state.current);
    }
  }

  void _replace(LinkedStore store) {
    state = state.copyWith(stores: [for (final s in state.stores) s.address == store.address ? store : s]);
  }

  /// Asks an address whether it is a DevLynq POS store. Throws a clear message when not.
  Future<StoreInfo> lookUp(String input) async {
    final address = normaliseStoreUrl(input);
    if (address.isEmpty) throw ApiException('Enter the store\'s web address, for example mystore.devlynq.com.');
    final Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(await Api(address).get<Map>('store'));
    } on ApiException catch (error) {
      if (error.status == 404 || error.status == 405) throw ApiException('This address is not a DevLynq POS store.');
      rethrow;
    } catch (_) {
      throw ApiException('This address is not a DevLynq POS store.');
    }
    if (data['app'] != 'devlynq-pos') throw ApiException('This address is not a DevLynq POS store.');
    return StoreInfo.fromJson(data, fallbackUrl: address);
  }

  Future<void> link(String input, StoreInfo info) async {
    final address = normaliseStoreUrl(input);
    final existing = state.stores.where((s) => s.address == address).toList();
    final store = existing.isEmpty ? LinkedStore(address: address, info: info) : existing.first.copyWith(info: info);
    state = state.copyWith(
      stores: [...state.stores.where((s) => s.address != address), store],
      current: address,
      clearSession: true,
    );
    await _save();
    if (store.signedIn) await refreshSession();
  }

  Future<void> select(String address) async {
    state = state.copyWith(current: address, clearSession: true);
    await _save();
    if (state.store?.signedIn ?? false) await refreshSession();
    _refreshInfo();
  }

  Future<void> unlink(String address) async {
    final store = state.stores.where((s) => s.address == address).firstOrNull;
    if (store?.signedIn ?? false) {
      try {
        await Api(store!.address, token: store.token).post('auth/logout');
      } catch (_) {
        // Unlinking still removes the device's copy of the token.
      }
    }
    final rest = state.stores.where((s) => s.address != address).toList();
    state = AppState(
      ready: true,
      stores: rest,
      current: state.current == address ? (rest.isEmpty ? null : rest.first.address) : state.current,
    );
    await _save();
    if (state.store?.signedIn ?? false) await refreshSession();
  }

  Future<void> signIn({required String username, required String password, required String device}) async {
    final store = state.store;
    if (store == null) return;
    final data = Map<String, dynamic>.from(
      await Api(store.address).post<Map>('auth/login', {
        'username': username.trim(),
        'password': password,
        'device_name': device.trim().isEmpty ? 'Phone' : device.trim(),
      }),
    );
    final info = data['store'] is Map ? StoreInfo.fromJson(Map<String, dynamic>.from(data['store'] as Map), fallbackUrl: store.address) : store.info;
    _replace(store.copyWith(token: data['token'].toString(), username: username.trim(), info: info));
    state = state.copyWith(session: Session.fromJson(data), clearNotice: true);
    await _save();
  }

  Future<void> refreshSession() async {
    final store = state.store;
    if (store == null || !store.signedIn) return;
    bool stillSignedInHere() => state.store?.address == store.address && state.store?.token == store.token;
    try {
      final data = Map<String, dynamic>.from(await Api(store.address, token: store.token).get<Map>('auth/me'));
      if (!stillSignedInHere()) return;
      final info = data['store'] is Map ? StoreInfo.fromJson(Map<String, dynamic>.from(data['store'] as Map), fallbackUrl: store.address) : null;
      if (info != null) _replace(state.store!.copyWith(info: info));
      state = state.copyWith(session: Session.fromJson(data));
      await _save();
    } on ApiException catch (error) {
      if (!stillSignedInHere()) return;
      if (error.status == 401 || error.status == 403) {
        await _dropToken(error.message);
      } else {
        // Offline or the store is down: keep the saved sign-in and show the error on screen.
        state = state.copyWith(notice: error.message);
      }
    }
  }

  Future<void> signOut() async {
    final store = state.store;
    if (store == null) return;
    try {
      await Api(store.address, token: store.token).post('auth/logout');
    } catch (_) {
      // Signed out on this device either way.
    }
    await _dropToken(null);
  }

  /// The store refused the token (signed out from Settings, idle, or disabled).
  void signedOutByStore() {
    if (state.store?.signedIn ?? false) {
      _dropToken('You were signed out by the store. Sign in again.');
    }
  }

  Future<void> _dropToken(String? notice) async {
    final store = state.store;
    if (store == null) return;
    _replace(store.copyWith(clearToken: true));
    state = state.copyWith(clearSession: true, notice: notice);
    await _save();
  }

  void clearNotice() => state = state.copyWith(clearNotice: true);

  Future<void> refreshStoreInfo() => _refreshInfo();

  /// Asks the store again now (Settings → App updates). Unlike the quiet
  /// refresh, a failure is thrown so the screen can say so.
  Future<LatestApp?> checkForUpdate() async {
    final store = state.store;
    if (store == null) return null;
    final info = await lookUp(store.address);
    final latest = state.store;
    if (latest != null && latest.address == store.address) {
      _replace(latest.copyWith(info: info));
      await _save();
    }
    return info.latestApp;
  }

  Future<void> _refreshInfo() async {
    final store = state.store;
    if (store == null) return;
    try {
      final info = await lookUp(store.address);
      final latest = state.store;
      if (latest != null && latest.address == store.address) {
        _replace(latest.copyWith(info: info));
        await _save();
      }
    } catch (_) {
      // Keep the saved look and name while offline.
    }
  }
}

/// "1.2.10" >= "1.2.9"
bool versionAtLeast(String current, String minimum) {
  List<int> parts(String v) => v.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final a = parts(current), b = parts(minimum);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return true;
}
