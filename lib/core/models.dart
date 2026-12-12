import 'package:intl/intl.dart';

double toDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString().replaceAll(RegExp(r'[^0-9.\-]'), '') ?? '') ?? 0;
}

int? toInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

class Currency {
  const Currency({
    this.symbol = r'$',
    this.position = 'before',
    this.precision = 2,
    this.thousand = ',',
    this.decimal = '.',
  });

  final String symbol;
  final String position;
  final int precision;
  final String thousand;
  final String decimal;

  factory Currency.fromJson(Map<String, dynamic>? json) => json == null
      ? const Currency()
      : Currency(
          symbol: json['symbol']?.toString() ?? r'$',
          position: json['position']?.toString() ?? 'before',
          precision: toInt(json['precision']) ?? 2,
          thousand: json['thousand_separator']?.toString() ?? ',',
          decimal: json['decimal_separator']?.toString() ?? '.',
        );

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'position': position,
        'precision': precision,
        'thousand_separator': thousand,
        'decimal_separator': decimal,
      };

  String format(num value) {
    final pattern = precision > 0 ? '#,##0.${'0' * precision}' : '#,##0';
    var text = NumberFormat(pattern, 'en_US').format(value.abs());
    text = text.replaceAll(',', '\u0000').replaceAll('.', decimal).replaceAll('\u0000', thousand);
    final sign = value < 0 ? '-' : '';
    return position == 'after' ? '$sign$text $symbol' : '$sign$symbol$text';
  }
}

/// What the store says about itself before anyone signs in.
class StoreInfo {
  const StoreInfo({
    required this.url,
    required this.name,
    this.logo,
    this.mobileEnabled = true,
    this.minAppVersion = '1.0.0',
    this.apiVersion = 1,
    this.theme = const {},
    this.currency = const Currency(),
    this.timezone,
    this.timeFormat,
  });

  final String url;
  final String name;
  final String? logo;
  final bool mobileEnabled;
  final String minAppVersion;
  final int apiVersion;
  final Map<String, dynamic> theme;
  final Currency currency;
  final String? timezone;

  /// Settings → General → Date → Time Format on the store: '12' or '24'.
  /// Null for stores from before Dec 11, 2026: the app then follows the phone.
  final String? timeFormat;

  factory StoreInfo.fromJson(Map<String, dynamic> json, {String? fallbackUrl}) => StoreInfo(
        url: (json['url']?.toString().isNotEmpty ?? false) ? json['url'].toString() : (fallbackUrl ?? ''),
        name: json['name']?.toString() ?? 'Store',
        logo: json['logo']?.toString(),
        mobileEnabled: json['mobile_enabled'] != false,
        minAppVersion: json['min_app_version']?.toString() ?? '1.0.0',
        apiVersion: toInt(json['api_version']) ?? 1,
        theme: Map<String, dynamic>.from(json['theme'] as Map? ?? const {}),
        currency: Currency.fromJson(json['currency'] as Map<String, dynamic>?),
        timezone: json['timezone']?.toString(),
        timeFormat: json['time_format']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'url': url,
        'name': name,
        'logo': logo,
        'mobile_enabled': mobileEnabled,
        'min_app_version': minAppVersion,
        'api_version': apiVersion,
        'theme': theme,
        'currency': currency.toJson(),
        'timezone': timezone,
        'time_format': timeFormat,
      };
}

/// A store saved on this device. The address the app talks to is [address]
/// (what staff linked); the store's own idea of its URL may differ locally.
class LinkedStore {
  const LinkedStore({required this.address, required this.info, this.token, this.username});

  final String address;
  final StoreInfo info;
  final String? token;
  final String? username;

  bool get signedIn => token != null && token!.isNotEmpty;

  LinkedStore copyWith({StoreInfo? info, String? token, String? username, bool clearToken = false}) => LinkedStore(
        address: address,
        info: info ?? this.info,
        token: clearToken ? null : (token ?? this.token),
        username: username ?? this.username,
      );

  factory LinkedStore.fromJson(Map<String, dynamic> json) => LinkedStore(
        address: json['address'].toString(),
        info: StoreInfo.fromJson(Map<String, dynamic>.from(json['info'] as Map), fallbackUrl: json['address'].toString()),
        token: json['token']?.toString(),
        username: json['username']?.toString(),
      );

  Map<String, dynamic> toJson() => {'address': address, 'info': info.toJson(), 'token': token, 'username': username};
}

class AppModule {
  const AppModule({
    required this.key,
    required this.group,
    required this.label,
    required this.icon,
    required this.type,
    this.crud,
    this.canCreate = false,
    this.canUpdate = false,
    this.canDelete = false,
  });

  final String key;
  final String group;
  final String label;
  final String icon;
  final String type;
  final String? crud;
  final bool canCreate;
  final bool canUpdate;
  final bool canDelete;

  bool get isList => type == 'list';

  factory AppModule.fromJson(Map<String, dynamic> json) {
    final abilities = Map<String, dynamic>.from(json['abilities'] as Map? ?? const {});
    return AppModule(
      key: json['key'].toString(),
      group: json['group']?.toString() ?? 'More',
      label: json['label']?.toString() ?? json['key'].toString(),
      icon: json['icon']?.toString() ?? '',
      type: json['type']?.toString() ?? 'native',
      crud: json['crud']?.toString(),
      canCreate: abilities['create'] == true,
      canUpdate: abilities['update'] == true,
      canDelete: abilities['delete'] == true,
    );
  }
}

/// The bills and coins the store counts (used when an older server doesn't say).
const defaultCashDenominations = [100.0, 50.0, 10.0, 5.0, 2.0, 1.0, 0.25];

class Session {
  const Session({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.roles,
    required this.permissions,
    required this.modules,
    this.register,
    this.memberName,
    this.registersOn = false,
    this.allowPartial = true,
    this.cashDenominations = defaultCashDenominations,
  });

  /// The store makes cashiers open a register before selling.
  final bool registersOn;

  /// The store accepts orders that are paid in part.
  final bool allowPartial;

  /// Bills and coins counted when a till is opened or closed, biggest first.
  final List<double> cashDenominations;

  final int userId;
  final String username;
  final String displayName;
  final List<String> roles;
  final Set<String> permissions;
  final List<AppModule> modules;
  final Map<String, dynamic>? register;
  final String? memberName;

  bool can(String permission) => permissions.contains(permission);
  bool has(String module) => modules.any((m) => m.key == module);
  AppModule? module(String key) {
    for (final m in modules) {
      if (m.key == key) return m;
    }
    return null;
  }

  factory Session.fromJson(Map<String, dynamic> json) {
    final user = Map<String, dynamic>.from(json['user'] as Map);
    final first = user['first_name']?.toString() ?? '';
    final last = user['last_name']?.toString() ?? '';
    final member = json['member'] as Map?;
    final full = '$first $last'.trim();
    return Session(
      userId: toInt(user['id']) ?? 0,
      username: user['username'].toString(),
      displayName: member?['name']?.toString() ?? (full.isNotEmpty ? full : user['username'].toString()),
      roles: [for (final r in (user['roles'] as List? ?? const [])) (r as Map)['name'].toString()],
      permissions: {for (final p in (user['permissions'] as List? ?? const [])) p.toString()},
      modules: [for (final m in (json['modules'] as List? ?? const [])) AppModule.fromJson(Map<String, dynamic>.from(m as Map))],
      register: json['register'] is Map ? Map<String, dynamic>.from(json['register'] as Map) : null,
      memberName: member?['name']?.toString(),
      registersOn: (json['pos'] as Map?)?['registers'] == true,
      allowPartial: (json['pos'] as Map?)?['allow_partial'] != false,
      cashDenominations: switch ((json['pos'] as Map?)?['cash_denominations']) {
        final List list when list.isNotEmpty => [for (final v in list) toDouble(v)],
        _ => defaultCashDenominations,
      },
    );
  }
}

/// The linked store's clock ('12' or '24'); set by the app from the store info.
/// Null means the store didn't say (older server), so the phone's own setting is used.
String? storeTimeFormat;

/// A time of day on the store's clock: "7:22 PM" or "19:22".
String formatTime(DateTime date) => switch (storeTimeFormat) {
      '12' => DateFormat('h:mm a').format(date),
      '24' => DateFormat('HH:mm').format(date),
      _ => DateFormat.jm().format(date),
    };

/// An hour label for charts on the store's clock: "7 PM" or "19:00".
String formatHour(DateTime date) => switch (storeTimeFormat) {
      '12' => DateFormat('h a').format(date),
      '24' => DateFormat('HH:00').format(date),
      _ => DateFormat.j().format(date),
    };

String shortDate(String? iso) {
  if (iso == null) return '';
  final date = DateTime.tryParse(iso)?.toLocal();
  if (date == null) return iso;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  final time = formatTime(date);
  if (day == today) return 'Today, $time';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday, $time';
  return '${DateFormat.MMMd().format(date)}, $time';
}
