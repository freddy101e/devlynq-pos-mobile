import 'dart:ui' as ui;
import 'package:dio/dio.dart';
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

  PrinterSettings copyWith({
    PrinterConnection? connection,
    String? address,
    String? name,
    int? paper,
    bool? autoPrint,
    bool clearPrinter = false,
  }) => PrinterSettings(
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
bool get nativePrintingSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

final printerProvider = NotifierProvider<PrinterController, PrinterSettings>(
  PrinterController.new,
);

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
        _ =>
          nativePrintingSupported
              ? PrinterConnection.bluetooth
              : PrinterConnection.network,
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
    if (!nativePrintingSupported || connection == PrinterConnection.network) {
      return const [];
    }
    try {
      final list =
          await _channel.invokeListMethod<Object?>(
            connection == PrinterConnection.usb
                ? 'getUsbDevices'
                : 'getBondedDevices',
          ) ??
          const [];
      return [
        for (final item in list)
          PrinterDevice.fromMap(Map<Object?, Object?>.from(item as Map)),
      ].where((d) => d.address.isNotEmpty).toList();
    } on PlatformException catch (error) {
      throw ApiException(error.message ?? 'Couldn\'t list printers.');
    }
  }

  Future<void> printLines(List<PrintLine> lines) async {
    if (!printingSupported) {
      throw ApiException('Printing works in the phone app.');
    }
    if (!state.ready) {
      throw ApiException('Choose a printer in Settings → Printer first.');
    }
    if (state.connection == PrinterConnection.network) {
      final (host, port) = parseNetworkAddress(state.address!);
      try {
        await sendToNetworkPrinter(host, port, EscPos.encode(lines));
      } on NetworkPrintException catch (error) {
        throw ApiException(error.message);
      }
      return;
    }
    if (!nativePrintingSupported) {
      throw ApiException(
        'Bluetooth and USB printing work in the Android app. Use a network printer on this device.',
      );
    }
    try {
      await _channel.invokeMethod<void>(
        state.connection == PrinterConnection.usb
            ? 'printUsbBytes'
            : 'printBytes',
        {'address': state.address, 'bytes': EscPos.encode(lines)},
      );
    } on PlatformException catch (error) {
      throw ApiException(error.message ?? 'The printer didn\'t answer.');
    }
  }

  /// Prints an order's receipt as the store lays it out.
  /// With [barista], the barista ticket follows when the store turned it on.
  Future<void> printOrder(int orderId, {bool barista = true}) async {
    final receipt = await _printReceipt('orders/$orderId/receipt');
    final ticket = receipt['barista'];
    if (barista && ticket is Map) {
      await printLines(ReceiptLayout(state.columns).barista(Map<String, dynamic>.from(ticket)));
    }
  }

  Future<void> printPayment(int orderId, int paymentId) async {
    await _printReceipt('orders/$orderId/payments/$paymentId/receipt');
  }

  Future<void> printRefund(int orderId, int refundId) async {
    await _printReceipt('orders/$orderId/refunds/$refundId/receipt');
  }

  Future<ReceiptRaster?> _logo(String? url) async {
    if (url == null || url.isEmpty) return null;
    final client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
      ),
    );
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || !['http', 'https'].contains(uri.scheme)) return null;
      final response = await client.get<List<int>>(
        devUrl(url),
        options: Options(
          responseType: ResponseType.bytes,
          headers: uri.host == devHost ? devHeaders : const <String, String>{},
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.length > 4 * 1024 * 1024) return null;
      return await ReceiptRaster.decode(
        Uint8List.fromList(bytes),
        maxWidth: state.paper >= 80 ? 384 : 288,
      );
    } catch (_) {
      // A missing or unsupported logo falls back to the business name.
      return null;
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> _printReceipt(String path) async {
    if (!state.ready) {
      throw ApiException('Choose a printer in Settings → Printer first.');
    }
    final receipt = Map<String, dynamic>.from(
      await ref.read(apiProvider).get<Map>(path),
    );
    final logo = await _logo(receipt['logo']?.toString());
    await printLines(ReceiptLayout(state.columns).build(receipt, logo: logo));
    return receipt;
  }

  Future<void> printTest() async {
    final info = ref.read(appProvider).store?.info;
    final store = info?.name ?? 'DevLynq POS';
    final logo = await _logo(info?.logo);
    final layout = ReceiptLayout(state.columns);
    await printLines([
      if (logo != null)
        PrintLine('', align: 1, raster: logo)
      else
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
  const PrintLine(
    this.text, {
    this.bold = false,
    this.align = 0,
    this.big = false,
    this.raster,
  });

  final String text;
  final bool bold;

  /// 0 left, 1 centre, 2 right.
  final int align;
  final bool big;
  final ReceiptRaster? raster;
}

/// Monochrome GS v 0 raster, bounded to the selected thermal paper width.
class ReceiptRaster {
  const ReceiptRaster(this.widthBytes, this.height, this.pixels);
  final int widthBytes;
  final int height;
  final Uint8List pixels;

  static Future<ReceiptRaster> decode(
    Uint8List bytes, {
    required int maxWidth,
  }) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final ui.ImageDescriptor descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
    } finally {
      buffer.dispose();
    }
    final scale = [
      1.0,
      maxWidth / descriptor.width,
      160 / descriptor.height,
    ].reduce((a, b) => a < b ? a : b);
    final codec = await descriptor.instantiateCodec(
      targetWidth: (descriptor.width * scale).round().clamp(1, maxWidth),
      targetHeight: (descriptor.height * scale).round().clamp(1, 160),
    );
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final widthBytes = (image.width + 7) ~/ 8;
        final pixels = Uint8List(widthBytes * image.height);
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            final i = (y * image.width + x) * 4;
            final alpha = rgba.getUint8(i + 3) / 255;
            final luminance =
                (.299 * rgba.getUint8(i) +
                        .587 * rgba.getUint8(i + 1) +
                        .114 * rgba.getUint8(i + 2)) *
                    alpha +
                255 * (1 - alpha);
            if (luminance < 160) {
              pixels[y * widthBytes + x ~/ 8] |= 0x80 >> (x % 8);
            }
          }
        }
        return ReceiptRaster(widthBytes, image.height, pixels);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
      descriptor.dispose();
    }
  }
}

/// Lays out the store's receipt lines ([left, right] pairs) for the paper width.
class ReceiptLayout {
  ReceiptLayout(this.columns);

  final int columns;

  String pair(String left, String right) {
    if (right.isEmpty) {
      return left.length > columns ? left.substring(0, columns) : left;
    }
    if (right.length >= columns) return '$left\n$right';
    final space = columns - right.length - 1;
    final l = left.length > space ? left.substring(0, space) : left;
    return '$l${' ' * (columns - l.length - right.length)}$right';
  }

  List<PrintLine> build(Map<String, dynamic> receipt, {ReceiptRaster? logo}) {
    List<List<String>> rows(Object? value) => [
      for (final row in (value as List? ?? const []))
        if (row is List)
          [
            row.isNotEmpty ? row[0]?.toString() ?? '' : '',
            row.length > 1 ? row[1]?.toString() ?? '' : '',
          ],
    ];
    final rule = PrintLine('-' * columns);
    final header = [
      for (final h in (receipt['header'] as List? ?? const [])) h.toString(),
    ];
    final out = <PrintLine>[];
    if (logo != null) out.add(PrintLine('', align: 1, raster: logo));
    for (var i = 0; i < header.length; i++) {
      if (logo != null &&
          i == 0 &&
          (receipt['business_name'] == null ||
              header[i] == receipt['business_name'])) {
        continue;
      }
      out.add(PrintLine(header[i], align: 1, bold: i == 0, big: i == 0));
    }
    if (receipt['title'] != null) {
      out.add(PrintLine(receipt['title'].toString(), align: 1, bold: true));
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
    final footer = [
      for (final f in (receipt['footer'] as List? ?? const [])) f.toString(),
    ];
    if (footer.isNotEmpty) {
      out.add(const PrintLine(''));
      for (final f in footer) {
        out.add(PrintLine(f, align: 1));
      }
    }
    return out;
  }
}

extension BaristaTicket on ReceiptLayout {
  /// What to make: drinks and their add-ons, no prices.
  List<PrintLine> barista(Map<String, dynamic> ticket) {
    final header = [for (final h in (ticket['header'] as List? ?? const [])) h.toString()];
    final out = <PrintLine>[
      for (var i = 0; i < header.length; i++) PrintLine(header[i], align: 1, bold: i == 0, big: i == 0),
      PrintLine('=' * columns),
    ];
    for (final line in (ticket['lines'] as List? ?? const [])) {
      final text = line.toString();
      out.add(PrintLine(pair(text, ''), bold: !text.startsWith(' ')));
    }
    final note = ticket['note']?.toString() ?? '';
    if (note.trim().isNotEmpty) {
      out.add(PrintLine('-' * columns));
      out.add(PrintLine(note.trim()));
    }
    return out;
  }
}

abstract final class EscPos {
  static List<int> encode(List<PrintLine> lines) {
    final out = <int>[0x1B, 0x40];
    for (final line in lines) {
      out.addAll([0x1B, 0x61, line.align.clamp(0, 2)]);
      final raster = line.raster;
      if (raster != null) {
        out.addAll([
          0x1D,
          0x76,
          0x30,
          0,
          raster.widthBytes & 255,
          raster.widthBytes >> 8,
          raster.height & 255,
          raster.height >> 8,
          ...raster.pixels,
          0x0A,
        ]);
        continue;
      }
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
