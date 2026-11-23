// التوقيع من صورة (D161 س-ج): الورقة تصير شفافة، والحبر يبقى، والصورة تُقص على التوقيع
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sufaraa_app/core/signature_image.dart';

void main() {
  test('ورقة رمادية فاتحة بخط داكن: الخلفية شفافة والقص على الخط', () {
    final photo = img.Image(width: 400, height: 300);
    img.fill(photo, color: img.ColorRgb8(225, 222, 215)); // ورقة تحت إضاءة الغرفة
    img.drawLine(photo, x1: 100, y1: 150, x2: 300, y2: 160, color: img.ColorRgb8(20, 30, 80), thickness: 6);
    final png = signatureFromPhoto(Uint8List.fromList(img.encodeJpg(photo, quality: 95)));
    expect(png, isNotNull);
    final out = img.decodePng(png!)!;
    expect(out.width, lessThan(260));
    expect(out.height, lessThan(60));
    expect(out.getPixel(0, 0).a, 0, reason: 'الزاوية من الورقة: شفافة');
    expect(out.getPixel(out.width ~/ 2, out.height ~/ 2).a, greaterThan(200), reason: 'وسط الخط: حبر');
  });

  test('صورة بلا حبر: لا توقيع', () {
    final blank = img.Image(width: 200, height: 100);
    img.fill(blank, color: img.ColorRgb8(240, 240, 240));
    expect(signatureFromPhoto(Uint8List.fromList(img.encodePng(blank))), isNull);
  });
}
