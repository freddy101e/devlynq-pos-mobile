import 'dart:async';
import 'dart:io';

import 'package:devlynq_pos/printing/network_send_io.dart';
import 'package:devlynq_pos/printing/printer.dart';
import 'package:flutter_test/flutter_test.dart';

/// Network receipt printing: a stand-in "printer" listens like a Rongta or
/// Epson on port 9100 and must receive exactly the receipt the app encodes.
void main() {
  test('reads the printer address, with port 9100 when none is given', () {
    expect(parseNetworkAddress('192.168.18.200'), ('192.168.18.200', 9100));
    expect(parseNetworkAddress('10.1.100.130:9100'), ('10.1.100.130', 9100));
    expect(parseNetworkAddress(' 192.168.18.200:9101 '), ('192.168.18.200', 9101));
  });

  test('sends the whole receipt to a network printer', () async {
    final printer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final received = Completer<List<int>>();
    printer.listen((client) {
      final bytes = <int>[];
      client.listen(bytes.addAll, onDone: () => received.complete(bytes));
    });

    final layout = ReceiptLayout(48);
    final lines = [
      const PrintLine('Mix & Sip', bold: true, align: 1, big: true),
      PrintLine('-' * 48),
      PrintLine(layout.pair('Mango Chamoyada 16oz', r'$12.00')),
      PrintLine(layout.pair('Total', r'$12.00'), bold: true),
    ];
    final bytes = EscPos.encode(lines);

    await sendToNetworkPrinter('127.0.0.1', printer.port, bytes);
    final got = await received.future.timeout(const Duration(seconds: 5));
    await printer.close();

    expect(got, bytes);
    expect(got.take(2), [0x1B, 0x40], reason: 'starts by resetting the printer');
    expect(got.skip(got.length - 4), [0x1D, 0x56, 0x42, 0x00], reason: 'ends with a paper cut');
    final text = String.fromCharCodes(got);
    expect(text, contains('Mango Chamoyada 16oz'));
    expect(text, contains(r'$12.00'));
    expect(layout.pair('Total', r'$12.00').length, 48, reason: '80 mm paper is 48 characters wide');
  });

  test('explains when nothing is listening at that address', () async {
    final unused = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = unused.port;
    await unused.close();

    expect(
      () => sendToNetworkPrinter('127.0.0.1', port, [0x1B, 0x40]),
      throwsA(isA<NetworkPrintException>().having((e) => e.message, 'message', contains('127.0.0.1:$port'))),
    );
  });
}
