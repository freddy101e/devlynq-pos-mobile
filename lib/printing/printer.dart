import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
import '../core/app_state.dart';
import 'network_send_stub.dart' if (dart.library.io) 'network_send_io.dart';

/// Receipt printing to 58/80 mm ESC/POS printers over Bluetooth or USB (Android,
/// native side in MainActivity.kt + UsbPrinterBridge.kt, from the original Mix &
/// Sip app) or over the network (any phone: the printer's IP, port 9100).
enum PrinterConnection { bluetooth, usb, network }

/// Default port for raw printing on network receipt printers.
const networkPrinterPort = 9100;

/// "10.1.100.130:9100" → (host, port). A bare IP gets port 9100.
(String, int) parseNetworkAddress(String address) {
  final text = address.trim();
  final colon = text.lastIndexOf(':');
  if (colon > 0) {
    final port = int.tryParse(text.substring(colon + 1));
    if (port != null) return (text.substring(0, colon), port);
  }
  return (text, networkPrinterPort);
}

class PrinterDevice {
  const PrinterDevice({required this.name, required this.address, this.note});

  final String name;
  final String address;
  final String? note;

  factory PrinterDevice.fromMap(Map<Object?, Object?> value) => PrinterDevice(
        name: value['name']?.toString() ?? 'Printer',
        address: value['address']?.toString() ?? '',
        note: value['note']?.toString(),
      );
}

@immutable
class PrinterSettings {
  const PrinterSettings({
    this.connection = PrinterConnection.bluetooth,
    this.address,
    this.name,
    this.paper = 58,
    this.autoPrint = true,
  });

  final PrinterConnection connection;
  final String? address;
  final String? name;
  final int paper;
  final bool autoPrint;

  bool get ready => address != null && address!.isNotEmpty;
  int get columns => paper >= 80 ? 48 : 32;

  PrinterSettings copyWith({PrinterConnection? connection, String? address, String? name, int? paper, bool? autoPrint, bool clearPrinter = false}) =>
      PrinterSettings(
        connection: connection ?? this.connection,
        address: clearPrinter ? null : (address ?? this.address),
        name: clearPrinter ? null : (name ?? this.name),
        paper: paper ?? this.paper,
        autoPrint: autoPrint ?? this.autoPrint,
      );
}

/// Printing works in the phone app (not the browser preview).
bool get printingSupported => !kIsWeb;

/// Bluetooth and USB printing need the Android native side.
bool get nativePrintingSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

final printerProvider = NotifierProvider<PrinterController, PrinterSettings>(PrinterController.new);

class PrinterController extends Notifier<PrinterSettings> {
  static const _channel = MethodChannel('devlynq_pos/printing');

  @override
  PrinterSettings build() {
    _load();
    return const PrinterSettings();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = PrinterSettings(
      connection: switch (prefs.getString('printer.connection')) {
        'usb' => PrinterConnection.usb,
        'network' => PrinterConnection.network,
        _ => nativePrintingSupported ? PrinterConnection.bluetooth : PrinterConnection.network,
      },
      address: prefs.getString('printer.address'),
      name: prefs.getString('printer.name'),
      paper: prefs.getInt('printer.paper') ?? 58,
      autoPrint: prefs.getBool('printer.auto') ?? true,
    );
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('printer.connection', state.connection.name);
    if (state.address == null) {
      await prefs.remove('printer.address');
      await prefs.remove('printer.name');
    } else {
      await prefs.setString('printer.address', state.address!);
      await prefs.setString('printer.name', state.name ?? '');
    }
    await prefs.setInt('printer.paper', state.paper);
    await prefs.setBool('printer.auto', state.autoPrint);
  }

  Future<void> update(PrinterSettings settings) async {
    state = settings;
    await _save();
  }

  Future<List<PrinterDevice>> devices(PrinterConnection connection) async {
    if (!nativePrintingSupported || connection == PrinterConnection.network) return const [];
    try {
      final list = await _channel.invokeListMethod<Object?>(connection == PrinterConnection.usb ? 'getUsbDevices' : 'getBondedDevices') ?? const [];
      return [
        for (final item in list) PrinterDevice.fromMap(Map<Object?, Object?>.from(item as Map)),
      ].where((d) => d.address.isNotEmpty).toList();
    } on PlatformException catch (error) {
      throw ApiException(error.message ?? 'Couldn\'t list printers.');
    }
  }

  Future<void> printLines(List<PrintLine> lines) async {
    if (!printingSupported) throw ApiException('Printing works in the phone app.');
    if (!state.ready) throw ApiException('Choose a printer in Settings → Printer first.');
    if (state.connection == PrinterConnection.network) {
      final (host, port) = parseNetworkAddress(state.address!);
      try {
        await sendToNetworkPrinter(host, port, EscPos.encode(lines));
      } on NetworkPrintException catch (error) {
        throw ApiException(error.message);
      }
      return;
    }
    if (!nativePrintingSupported) throw ApiException('Bluetooth and USB printing work in the Android app. Use a network printer on this device.');
    try {
      await _channel.invokeMethod<void>(state.connection == PrinterConnection.usb ? 'printUsbBytes' : 'printBytes', {
        'address': state.address,
        'bytes': EscPos.encode(lines),
      });
    } on PlatformException catch (error) {
      throw ApiException(error.message ?? 'The printer didn\'t answer.');
    }
  }

  /// Prints an order's receipt as the store lays it out.
  Future<void> printOrder(int orderId) async {
    final receipt = Map<String, dynamic>.from(await ref.read(apiProvider).get<Map>('orders/$orderId/receipt'));
    await printLines(ReceiptLayout(state.columns).build(receipt));
  }

  Future<void> printTest() async {
    final store = ref.read(appProvider).store?.info.name ?? 'DevLynq POS';
    final layout = ReceiptLayout(state.columns);
    await printLines([
      PrintLine(store, bold: true, align: 1, big: true),
      PrintLine('Test receipt', align: 1),
      PrintLine('-' * state.columns),
      PrintLine(layout.pair('Printer', state.name ?? '')),
      PrintLine(layout.pair('Paper', '${state.paper} mm')),
      PrintLine('-' * state.columns),
      const PrintLine('If you can read this, printing works.', align: 1),
    ]);
  }
}

class PrintLine {
  const PrintLine(this.text, {this.bold = false, this.align = 0, this.big = false});

  final String text;
  final bool bold;

  /// 0 left, 1 centre, 2 right.
  final int align;
  final bool big;
}

/// Lays out the store's receipt lines ([left, right] pairs) for the paper width.
class ReceiptLayout {
  ReceiptLayout(this.columns);

  final int columns;

  String pair(String left, String right) {
    if (right.isEmpty) return left.length > columns ? left.substring(0, columns) : left;
    final space = columns - right.length - 1;
    final l = left.length > space ? left.substring(0, space) : left;
    return '$l${' ' * (columns - l.length - right.length)}$right';
  }

  List<PrintLine> build(Map<String, dynamic> receipt) {
    List<List<String>> rows(Object? value) => [
          for (final row in (value as List? ?? const []))
            if (row is List) [row.isNotEmpty ? row[0]?.toString() ?? '' : '', row.length > 1 ? row[1]?.toString() ?? '' : ''],
        ];
    final rule = PrintLine('-' * columns);
    final header = [for (final h in (receipt['header'] as List? ?? const [])) h.toString()];
    final out = <PrintLine>[];
    for (var i = 0; i < header.length; i++) {
      out.add(PrintLine(header[i], align: 1, bold: i == 0, big: i == 0));
    }
    out.add(rule);
    for (final r in rows(receipt['meta'])) {
      out.add(PrintLine(pair(r[0], r[1])));
    }
    out.add(rule);
    for (final item in (receipt['items'] as List? ?? const [])) {
      for (final r in rows((item as Map)['lines'])) {
        out.add(PrintLine(pair(r[0], r[1])));
      }
    }
    out.add(rule);
    final totals = rows(receipt['totals']);
    for (var i = 0; i < totals.length; i++) {
      final last = i == totals.length - 1;
      out.add(PrintLine(pair(totals[i][0], totals[i][1]), bold: last));
    }
    final payments = rows(receipt['payments']);
    if (payments.isNotEmpty) {
      out.add(rule);
      for (final r in payments) {
        out.add(PrintLine(pair(r[0], r[1])));
      }
    }
    final footer = [for (final f in (receipt['footer'] as List? ?? const [])) f.toString()];
    if (footer.isNotEmpty) {
      out.add(const PrintLine(''));
      for (final f in footer) {
        out.add(PrintLine(f, align: 1));
      }
    }
    return out;
  }
}

abstract final class EscPos {
  static List<int> encode(List<PrintLine> lines) {
    final out = <int>[0x1B, 0x40];
    for (final line in lines) {
      out.addAll([0x1B, 0x61, line.align.clamp(0, 2)]);
      out.addAll([0x1B, 0x45, line.bold ? 1 : 0]);
      out.addAll([0x1D, 0x21, line.big ? 0x11 : 0x00]);
      out.addAll(line.text.runes.map((r) => r <= 0xFF ? r : 0x3F));
      out.add(0x0A);
    }
    out.addAll([0x1B, 0x45, 0, 0x1D, 0x21, 0, 0x1B, 0x61, 0, 0x0A, 0x0A, 0x0A]);
    // Partial cut where the printer has a cutter; printers without one ignore it.
    out.addAll([0x1D, 0x56, 0x42, 0x00]);
    return out;
  }
}
