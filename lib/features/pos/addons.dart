import 'package:flutter/foundation.dart';

import '../../core/models.dart';

/// A drink add-on group (Milk, Extras…), set up on the store in Inventory → Add-ons.
@immutable
class AddonGroup {
  const AddonGroup({
    required this.id,
    required this.name,
    required this.many,
    required this.minChoices,
    required this.maxChoices,
    required this.maxPerOption,
    required this.options,
  });

  final int id;
  final String name;

  /// Pick any (true) or pick one (false).
  final bool many;
  final int minChoices;

  /// 0 means no limit.
  final int maxChoices;
  final int maxPerOption;
  final List<AddonChoice> options;

  bool get required => minChoices > 0;

  factory AddonGroup.fromJson(Map<String, dynamic> json) => AddonGroup(
    id: toInt(json['id']) ?? 0,
    name: json['name']?.toString() ?? '',
    many: json['selection'] == 'many',
    minChoices: toInt(json['min_choices']) ?? 0,
    maxChoices: toInt(json['max_choices']) ?? 0,
    maxPerOption: (toInt(json['max_per_option']) ?? 1).clamp(1, 99),
    options: [
      for (final o in (json['options'] as List? ?? const []))
        AddonChoice.fromJson(
          Map<String, dynamic>.from(o as Map),
          group: json['name']?.toString() ?? '',
        ),
    ],
  );

  static List<AddonGroup> listFrom(Object? value) => [
    for (final g in (value as List? ?? const []))
      if (g is Map) AddonGroup.fromJson(Map<String, dynamic>.from(g)),
  ];
}

@immutable
class AddonChoice {
  const AddonChoice({
    required this.id,
    required this.name,
    required this.price,
    required this.group,
    this.isDefault = false,
  });

  final int id;
  final String name;
  final double price;
  final String group;
  final bool isDefault;

  factory AddonChoice.fromJson(
    Map<String, dynamic> json, {
    String group = '',
  }) => AddonChoice(
    id: toInt(json['id']) ?? 0,
    name: json['name']?.toString() ?? '',
    price: toDouble(json['price']),
    group: group,
    isDefault: json['is_default'] == true || json['is_default'] == 1,
  );
}

/// One add-on picked for a cart line, [quantity] times (Extra shot ×2).
@immutable
class CartAddon {
  const CartAddon({
    required this.optionId,
    required this.name,
    required this.price,
    this.quantity = 1,
    this.group = '',
  });

  final int optionId;
  final String name;
  final double price;
  final int quantity;
  final String group;

  String get label => quantity > 1 ? '$name ×$quantity' : name;

  /// The store works the price out again; only the option and the count matter to it.
  Map<String, dynamic> toOrder() => {
    'option_id': optionId,
    'quantity': quantity,
  };

  factory CartAddon.fromJson(Map<String, dynamic> json) => CartAddon(
    optionId: toInt(json['option_id']) ?? toInt(json['addon_option_id']) ?? 0,
    name: json['name']?.toString() ?? '',
    price: toDouble(json['price']),
    quantity: toInt(json['quantity']) ?? 1,
    group: json['group_name']?.toString() ?? '',
  );

  static List<CartAddon> listFrom(Object? value) => [
    for (final a in (value as List? ?? const []))
      if (a is Map) CartAddon.fromJson(Map<String, dynamic>.from(a)),
  ];
}

double addonsPrice(List<CartAddon> addons) =>
    addons.fold(0, (sum, a) => sum + a.price * a.quantity);

/// Same picks give the same key, whatever order they were tapped in.
String addonsKey(List<CartAddon> addons) {
  final parts = [for (final a in addons) '${a.optionId}x${a.quantity}']..sort();
  return parts.join(',');
}
