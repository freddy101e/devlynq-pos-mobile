import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import 'addons.dart';

class PosCategory {
  const PosCategory({required this.id, required this.name, this.count = 0});

  final int id;
  final String name;
  final int count;

  factory PosCategory.fromJson(Map<String, dynamic> json) => PosCategory(
        id: toInt(json['id']) ?? 0,
        name: json['name']?.toString() ?? '',
        count: toInt(json['total_items']) ?? 0,
      );
}

class UnitOption {
  const UnitOption({
    required this.id,
    required this.unitId,
    required this.name,
    required this.price,
    required this.stock,
  });

  /// The unit-quantity id the order needs.
  final int id;
  final int unitId;
  final String name;
  final double price;
  final double stock;

  factory UnitOption.fromJson(Map<String, dynamic> json) {
    final unit = json['unit'] is Map ? Map<String, dynamic>.from(json['unit'] as Map) : const <String, dynamic>{};
    return UnitOption(
      id: toInt(json['id']) ?? 0,
      unitId: toInt(json['unit_id']) ?? toInt(unit['id']) ?? 0,
      name: unit['name']?.toString() ?? 'Each',
      price: toDouble(json['sale_price']),
      stock: toDouble(json['quantity']),
    );
  }
}

class PosProduct {
  const PosProduct({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.units,
    this.image,
    this.stockManaged = false,
    this.categoryName,
    this.addonGroups,
  });

  /// Drink add-on groups, when the store sent them with the product (null: ask for them).
  final List<AddonGroup>? addonGroups;

  final int id;
  final String name;
  final int? categoryId;
  final String? categoryName;
  final List<UnitOption> units;
  final String? image;
  final bool stockManaged;

  double get fromPrice => units.isEmpty ? 0 : units.map((u) => u.price).reduce((a, b) => a < b ? a : b);

  factory PosProduct.fromJson(Map<String, dynamic> json, {String? baseUrl}) {
    final galleries = (json['galleries'] as List? ?? const []).whereType<Map>().toList();
    Map? featured;
    for (final g in galleries) {
      if (g['featured'] == true || g['featured'] == 1) featured = g;
    }
    featured ??= galleries.isEmpty ? null : galleries.first;
    var image = featured?['url']?.toString() ?? json['preview_url']?.toString();
    if (image != null && image.isEmpty) image = null;
    if (image != null && image.startsWith('/') && baseUrl != null) image = '$baseUrl$image';
    final units = [
      for (final u in (json['unit_quantities'] as List? ?? const []))
        if ((u as Map)['visible'] != 0 && u['visible'] != false) UnitOption.fromJson(Map<String, dynamic>.from(u)),
    ];
    return PosProduct(
      id: toInt(json['id']) ?? 0,
      name: json['name']?.toString() ?? '',
      categoryId: toInt(json['category_id']),
      units: units,
      image: image,
      stockManaged: json['stock_management'] == 'enabled',
      addonGroups: json.containsKey('addon_groups') ? AddonGroup.listFrom(json['addon_groups']) : null,
    );
  }
}

/// Why a line is free (store Settings → Features → Rewards), as the store names it.
const freeReasons = {'birthday': 'Birthday treat', 'loyalty_card': 'Loyalty reward'};

/// Loyalty card answers kept on a sale paid in full.
const loyaltyCardAnswers = {'received': 'Card received', 'given': 'Card given', 'skipped': 'Not asked / continued'};

const _keep = Object();

@immutable
class CartLine {
  const CartLine({
    required this.productId,
    required this.name,
    required this.categoryId,
    required this.unit,
    required this.quantity,
    required this.price,
    this.addons = const [],
    this.freeReason,
  });

  /// Set when the line is given free ('birthday' or 'loyalty_card'). [price] stays the
  /// regular price (shown as "was"); the line costs nothing and the store prices it at 0.
  final String? freeReason;

  bool get isFree => freeReason != null;

  /// Drink add-ons; [price] already includes them.
  final List<CartAddon> addons;

  final int productId;
  final String name;
  final int? categoryId;
  final UnitOption unit;
  final double quantity;
  final double price;

  double get total => isFree ? 0 : price * quantity;
  String get key => '$productId:${unit.id}:${addonsKey(addons)}${isFree ? ':free:$freeReason' : ''}';

  CartLine copyWith({double? quantity, List<CartAddon>? addons, double? price, Object? freeReason = _keep}) => CartLine(
        productId: productId,
        name: name,
        categoryId: categoryId,
        unit: unit,
        quantity: quantity ?? this.quantity,
        price: price ?? this.price,
        addons: addons ?? this.addons,
        freeReason: identical(freeReason, _keep) ? this.freeReason : freeReason as String?,
      );

  Map<String, dynamic> toOrder() => {
        'product_id': productId,
        'unit_quantity_id': unit.id,
        'unit_id': unit.unitId,
        'quantity': quantity,
        'unit_price': isFree ? 0 : price,
        'total_price': total,
        'addons': [for (final a in addons) a.toOrder()],
        // Always sent, so a saved free line charged again is saved as charged.
        'complimentary_reason': freeReason,
      };
}

@immutable
class Cart {
  const Cart({
    this.lines = const [],
    this.customerId,
    this.customerName,
    this.orderId,
    this.orderCode,
    this.paidBefore = 0,
    this.previousPayments = const [],
    this.loyaltyCard,
  });

  /// The answer to the loyalty card question ('received', 'given', 'skipped'), once asked.
  final String? loyaltyCard;

  /// Payments already on an opened order; they must be sent back with their ids.
  final List<Map<String, dynamic>> previousPayments;

  final List<CartLine> lines;
  final int? customerId;
  final String? customerName;

  /// Set when a held or unpaid order was opened for editing.
  final int? orderId;
  final String? orderCode;

  /// What was already paid on that order.
  final double paidBefore;

  double get total => lines.fold(0, (sum, line) => sum + line.total);
  double get due => (total - paidBefore).clamp(0, double.infinity).toDouble();
  double get count => lines.fold(0, (sum, line) => sum + line.quantity);
  bool get isEmpty => lines.isEmpty;

  Cart copyWith({
    List<CartLine>? lines,
    int? customerId,
    String? customerName,
    bool clearCustomer = false,
    String? loyaltyCard,
  }) =>
      Cart(
        lines: lines ?? this.lines,
        customerId: clearCustomer ? null : (customerId ?? this.customerId),
        customerName: clearCustomer ? null : (customerName ?? this.customerName),
        orderId: orderId,
        orderCode: orderCode,
        paidBefore: paidBefore,
        previousPayments: previousPayments,
        loyaltyCard: loyaltyCard ?? this.loyaltyCard,
      );

  /// The order as the store's POS expects it. [payments] are the new ones.
  Map<String, dynamic> toOrder({List<Map<String, dynamic>> payments = const [], bool hold = false, String? title, int? registerId}) => {
        'customer_id': ?customerId,
        'type': {'identifier': 'takeaway'},
        'products': [for (final l in lines) l.toOrder()],
        'subtotal': total,
        'total': total,
        'payments': [
          for (final p in previousPayments) {'id': p['id'], 'identifier': p['identifier'], 'value': p['value']},
          ...payments,
        ],
        if (hold) 'payment_status': 'hold',
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
        'register_id': ?registerId,
        'loyalty_card_status': ?loyaltyCard,
      };
}

final cartProvider = NotifierProvider<CartController, Cart>(CartController.new);

class CartController extends Notifier<Cart> {
  @override
  Cart build() {
    // A new store or user starts with an empty cart.
    ref.watch(appProvider.select((s) => '${s.current}:${s.session?.userId}'));
    return const Cart();
  }

  void add(PosProduct product, UnitOption unit, {double quantity = 1, List<CartAddon> addons = const []}) {
    final key = '${product.id}:${unit.id}:${addonsKey(addons)}';
    final lines = [...state.lines];
    final index = lines.indexWhere((l) => l.key == key);
    if (index >= 0) {
      lines[index] = lines[index].copyWith(quantity: lines[index].quantity + quantity);
    } else {
      lines.add(CartLine(
        productId: product.id,
        name: product.name,
        categoryId: product.categoryId,
        unit: unit,
        quantity: quantity,
        price: unit.price + addonsPrice(addons),
        addons: addons,
      ));
    }
    state = state.copyWith(lines: lines);
  }

  /// Changes a line's add-ons; the price moves by the difference.
  void setAddons(String key, List<CartAddon> addons) {
    final lines = <CartLine>[];
    for (final l in state.lines) {
      final line = l.key != key ? l : l.copyWith(addons: addons, price: l.price - addonsPrice(l.addons) + addonsPrice(addons));
      // Joins a line that already has the same drink and add-ons.
      final same = lines.indexWhere((x) => x.key == line.key);
      if (same >= 0) {
        lines[same] = lines[same].copyWith(quantity: lines[same].quantity + line.quantity);
      } else {
        lines.add(line);
      }
    }
    state = state.copyWith(lines: lines);
  }

  /// Gives [quantity] units of a line free for [reason]; fewer than the whole line splits
  /// it (the rest stays at the regular price). A null [reason] charges the line again.
  void makeFree(String key, String? reason, {double? quantity}) {
    final lines = <CartLine>[];
    void put(CartLine line) {
      final same = lines.indexWhere((x) => x.key == line.key);
      if (same >= 0) {
        lines[same] = lines[same].copyWith(quantity: lines[same].quantity + line.quantity);
      } else {
        lines.add(line);
      }
    }

    for (final l in state.lines) {
      if (l.key != key) {
        put(l);
      } else if (reason == null || quantity == null || quantity >= l.quantity) {
        put(l.copyWith(freeReason: reason));
      } else {
        put(l.copyWith(quantity: l.quantity - quantity));
        put(l.copyWith(quantity: quantity, freeReason: reason));
      }
    }
    state = state.copyWith(lines: lines);
  }

  void setLoyaltyCard(String answer) => state = state.copyWith(loyaltyCard: answer);

  void setQuantity(String key, double quantity) {
    state = state.copyWith(
      lines: [
        for (final l in state.lines)
          if (l.key != key) l else if (quantity > 0) l.copyWith(quantity: quantity),
      ],
    );
  }

  void remove(String key) => setQuantity(key, 0);

  void setCustomer(int? id, String? name) =>
      state = id == null ? state.copyWith(clearCustomer: true) : state.copyWith(customerId: id, customerName: name);

  void clear() => state = const Cart();

  /// Loads a held or unpaid order so it can be changed and paid.
  void loadOrder(Map<String, dynamic> order) {
    final lines = <CartLine>[
      for (final p in (order['products'] as List? ?? const []))
        if ((p as Map)['status'] != 'returned')
          CartLine(
            productId: toInt(p['product_id']) ?? 0,
            name: p['name']?.toString() ?? '',
            categoryId: toInt(p['category_id']),
            unit: UnitOption(
              id: toInt(p['unit_quantity_id']) ?? 0,
              unitId: toInt(p['unit_id']) ?? 0,
              name: p['unit']?.toString() ?? '',
              price: toDouble(p['unit_price']),
              stock: 0,
            ),
            quantity: toDouble(p['quantity']),
            // A free line comes back at 0; keep its regular price so it can be charged again.
            price: freeReasons.containsKey(p['complimentary_reason']) ? toDouble(p['complimentary_unit_price']) : toDouble(p['unit_price']),
            addons: CartAddon.listFrom(p['addons']),
            freeReason: freeReasons.containsKey(p['complimentary_reason']) ? p['complimentary_reason'].toString() : null,
          ),
    ];
    final previous = [for (final p in (order['payments'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
    final paid = previous.fold<double>(0, (sum, p) => sum + toDouble(p['value']));
    state = Cart(
      previousPayments: previous,
      lines: lines,
      customerId: toInt(order['customer_id']),
      customerName: order['customer']?.toString(),
      orderId: toInt(order['id']),
      orderCode: order['code']?.toString(),
      paidBefore: paid,
      loyaltyCard: loyaltyCardAnswers.containsKey(order['loyalty_card_status']) ? order['loyalty_card_status'].toString() : null,
    );
  }
}
