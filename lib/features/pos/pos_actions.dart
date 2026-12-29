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
  if (cart.isEmpty) throw ApiException('Add a product first.');

  final app = ref.read(appProvider.notifier);
  final before = ref.read(appProvider);
  if (before.session?.registersOn == true) {
    await app.refreshSession();
    if (!ref.context.mounted) throw ApiException('Checkout was dismissed.');
  }
  final current = ref.read(appProvider);
  final session = current.session;
  if (session == null ||
      session.userId != before.session?.userId ||
      current.store?.address != before.store?.address ||
      current.store?.token != before.store?.token) {
    throw ApiException('Your sign-in changed. Open checkout again.');
  }
  final registerId = toInt(session.register?['id']);
  if (session.registersOn && registerId == null) {
    throw ApiException('No cash register is available. Open one under More → Cash register, or have a shared till opened, then try again.');
  }

  final api = ref.read(apiProvider);
  final body = cart.toOrder(payments: payments, hold: hold, title: title, registerId: registerId);
  final Map response;
  try {
    response = cart.orderId == null ? await api.post<Map>('orders', body) : await api.put<Map>('orders/${cart.orderId}', body);
  } on ApiException catch (error) {
    // The till can close after the session check. Refresh the UI without retrying the sale.
    if (session.registersOn && !error.signedOut && ref.context.mounted) {
      await app.refreshSession();
    }
    rethrow;
  }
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
