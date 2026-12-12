import 'dart:async';
import 'package:devlynq_pos/core/api.dart';
import 'package:devlynq_pos/printing/printer.dart';
import 'package:devlynq_pos/printing/receipt_print_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class TestPrinter extends PrinterController {
  final calls = <String>[];
  Completer<void>? pending;
  bool fail = false;
  @override
  PrinterSettings build() =>
      const PrinterSettings(address: 'printer', autoPrint: true);
  @override
  Future<void> printPayment(int orderId, int paymentId) async {
    calls.add('payment:$orderId:$paymentId');
    if (pending != null) await pending!.future;
    if (fail) throw ApiException('Printer offline');
  }

  @override
  Future<void> printRefund(int orderId, int refundId) async {
    calls.add('refund:$orderId:$refundId');
  }
}

void main() {
  testWidgets(
    'reprint targets the payment and prevents duplicate taps while printing',
    (tester) async {
      final printer = TestPrinter()..pending = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [printerProvider.overrideWith(() => printer)],
          child: const MaterialApp(
            home: Scaffold(body: ReceiptPrintButton(orderId: 1, paymentId: 21)),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Print payment receipt'));
      await tester.pump();
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(printer.calls, ['payment:1:21']);
      printer.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Receipt sent to printer.'), findsOneWidget);
    },
  );

  testWidgets('refund reprint uses its own document', (tester) async {
    final printer = TestPrinter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [printerProvider.overrideWith(() => printer)],
        child: const MaterialApp(
          home: Scaffold(body: ReceiptPrintButton(orderId: 1, refundId: 41)),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Print refund receipt'));
    await tester.pumpAndSettle();
    expect(printer.calls, ['refund:1:41']);
  });

  testWidgets(
    'automatic receipt failure leaves the saved transaction successful',
    (tester) async {
      final printer = TestPrinter()..fail = true;
      var completed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [printerProvider.overrideWith(() => printer)],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () async {
                    await autoPrintReceipt(
                      context,
                      ref,
                      orderId: 1,
                      paymentId: 21,
                    );
                    completed = true;
                  },
                  child: const Text('Saved payment'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Saved payment'));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
      expect(printer.calls, ['payment:1:21']);
      expect(
        find.textContaining('Saved. Receipt could not print:'),
        findsOneWidget,
      );
    },
  );
}
