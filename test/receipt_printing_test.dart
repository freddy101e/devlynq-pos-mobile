import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:devlynq_pos/printing/printer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final receipt = <String, dynamic>{
    'business_name': 'Example Store',
    'header': ['Example Store', 'Belize City'],
    'title': 'Payment receipt',
    'meta': [
      ['Payment', '#21'],
    ],
    'items': [],
    'totals': [
      ['Amount received', r'$6.00'],
    ],
  };

  test(
    'logo replaces business name and produces a centered raster command',
    () {
      final logo = ReceiptRaster(1, 1, Uint8List.fromList([0x80]));
      final lines = ReceiptLayout(32).build(receipt, logo: logo);
      final bytes = EscPos.encode(lines);
      final text = String.fromCharCodes(bytes);
      expect(text, isNot(contains('Example Store')));
      expect(text, contains('Belize City'));
      expect(text, contains('Payment receipt'));
      expect(text, contains(r'$6.00'));
      expect(
        bytes,
        containsAllInOrder([
          0x1b,
          0x61,
          1,
          0x1d,
          0x76,
          0x30,
          0,
          1,
          0,
          1,
          0,
          0x80,
        ]),
      );
    },
  );

  test('missing or unusable logo retains the business name', () {
    final lines = ReceiptLayout(48).build({...receipt, 'logo': 'missing.png'});
    expect(lines.first.text, 'Example Store');
    expect(lines.first.bold, isTrue);
    expect(lines.first.raster, isNull);
    expect(
      () => ReceiptLayout(32).pair('Total', '1234567890' * 4),
      returnsNormally,
    );
  });

  test('transparent pixels print white and black pixels print black', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 1, 1),
      ui.Paint()..color = const ui.Color(0xff000000),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(8, 1);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final raster = await ReceiptRaster.decode(
      png.buffer.asUint8List(),
      maxWidth: 288,
    );
    expect(raster.widthBytes, 1);
    expect(raster.height, 1);
    expect(raster.pixels, [0x80]);
    image.dispose();
    picture.dispose();
  });

  test('large logos are scaled inside the paper width and height', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff000000), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(1200, 600);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final raster = await ReceiptRaster.decode(
      png.buffer.asUint8List(),
      maxWidth: 288,
    );
    expect(raster.widthBytes * 8, lessThanOrEqualTo(288));
    expect(raster.height, lessThanOrEqualTo(160));
    image.dispose();
    picture.dispose();
  });
}
