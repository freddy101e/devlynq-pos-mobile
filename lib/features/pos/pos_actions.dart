import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../printing/printer.dart';
import 'pos_models.dart';

class PaymentType {
  const PaymentType({required this.identifier, required this.label, this.customerAccount = false});

  final String identifier;
  final String label;
  final bool customerAccount;

  factory PaymentType.fromJson(Map<String, dynamic> json) => PaymentType(
        identifier: json['identifier'].toString(),
        label: json['label']?.toString() ?? json['identifier'].toString(),
        customerAccount: json['customer_account'] == true,
      );
}

final paymentTypesProvider = FutureProvider.autoDispose<List<PaymentType>>((ref) async {
  final list = await ref.watch(apiProvider).get<List>('payment-types');
  ref.keepAlive();
  return [for (final p in list) PaymentType.fromJson(Map<String, dynamic>.from(p as Map))];
});

/// What happened after an order was saved.
class SaleResult {
  const SaleResult({required this.orderId, required this.code, required this.status, required this.total, required this.change, this.printError});

  final int orderId;
  final String code;
  final String status;
  final double total;
  final double change;
  final String? printError;
}

/// Saves the cart as a sale (with payments) or a held order. Same server checks
/// as the web POS: prices, stock, permissions and the open register.
Future<SaleResult> submitCart(
  WidgetRef ref, {
  List<Map<String, dynamic>> payments = const [],
  bool hold = false,
  String? title,
}) async {
  final cart = ref.read(cartProvider);
  final session = ref.read(appProvider).session!;
  if (cart.isEmpty) throw ApiException('Add a product first.');
  if (session.registersOn && session.register == null) {
    throw ApiException('Open the cash register before selling. Go to More → Cash register.');
  }

  final api = ref.read(apiProvider);
  final body = cart.toOrder(payments: payments, hold: hold, title: title, registerId: toInt(session.register?['id']));
  final response = Map<String, dynamic>.from(
    cart.orderId == null ? await api.post<Map>('orders', body) : await api.put<Map>('orders/${cart.orderId}', body),
  );
  final order = Map<String, dynamic>.from((response['data'] as Map?)?['order'] as Map? ?? const {});
  final result = SaleResult(
    orderId: toInt(order['id']) ?? 0,
    code: order['code']?.toString() ?? '',
    status: order['payment_status']?.toString() ?? '',
    total: toDouble(order['total']),
    change: toDouble(order['change']),
  );
  ref.read(cartProvider.notifier).clear();
  ref.read(salesVersionProvider.notifier).bump();

  // Print the receipt for a sale when a printer is set to print on its own.
  final printer = ref.read(printerProvider);
  if (!hold && result.orderId > 0 && printingSupported && printer.ready && printer.autoPrint) {
    try {
      await ref.read(printerProvider.notifier).printOrder(result.orderId);
    } catch (error) {
      return SaleResult(
        orderId: result.orderId,
        code: result.code,
        status: result.status,
        total: result.total,
        change: result.change,
        printError: ApiException.from(error).message,
      );
    }
  }
  return result;
}
