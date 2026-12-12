import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/api.dart';
import '../widgets/common.dart';
import 'printer.dart';

/// Called only after the store confirms the transaction. Printing never retries it.
Future<void> autoPrintReceipt(
  BuildContext context,
  WidgetRef ref, {
  required int orderId,
  int? paymentId,
  int? refundId,
}) async {
  final settings = ref.read(printerProvider);
  if (!printingSupported ||
      !settings.ready ||
      !settings.autoPrint ||
      (paymentId == null && refundId == null)) {
    return;
  }
  try {
    final printer = ref.read(printerProvider.notifier);
    if (refundId != null) {
      await printer.printRefund(orderId, refundId);
    } else {
      await printer.printPayment(orderId, paymentId!);
    }
  } catch (error) {
    if (context.mounted) {
      showMessage(
        context,
        'Saved. Receipt could not print: ${ApiException.from(error).message} Reprint it from the history.',
      );
    }
  }
}

class ReceiptPrintButton extends ConsumerStatefulWidget {
  const ReceiptPrintButton({
    super.key,
    required this.orderId,
    this.paymentId,
    this.refundId,
  });
  final int orderId;
  final int? paymentId;
  final int? refundId;
  @override
  ConsumerState<ReceiptPrintButton> createState() => _ReceiptPrintButtonState();
}

class _ReceiptPrintButtonState extends ConsumerState<ReceiptPrintButton> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: widget.refundId != null
        ? 'Print refund receipt'
        : 'Print payment receipt',
    icon: _busy
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.print_outlined),
    onPressed: _busy
        ? null
        : () async {
            setState(() => _busy = true);
            try {
              final printer = ref.read(printerProvider.notifier);
              if (widget.refundId != null) {
                await printer.printRefund(widget.orderId, widget.refundId!);
              } else {
                await printer.printPayment(widget.orderId, widget.paymentId!);
              }
              if (context.mounted) {
                showMessage(context, 'Receipt sent to printer.');
              }
            } catch (error) {
              if (context.mounted) {
                showMessage(context, ApiException.from(error).message);
              }
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
  );
}
