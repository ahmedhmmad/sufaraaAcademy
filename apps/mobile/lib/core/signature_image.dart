import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// توقيع من صورة (D161 س-ج): يزيل خلفية الورقة ويُبقي الحبر، ثم يقص الصورة على التوقيع ويحفظها PNG شفافة.
/// - العتبة من سطوع الورقة نفسها (متوسط الإطار الخارجي)، فتعمل مع الإضاءة المتفاوتة في صور الجوال.
/// - ما كان أفتح من العتبة شفاف، وما بينها وبين الأغمق شفافية متدرجة فتبقى الحواف ناعمة.
/// - يعيد null إن لم يُعثر على حبر.
Uint8List? signatureFromPhoto(Uint8List bytes, {int maxWidth = 900}) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var src = img.bakeOrientation(decoded);
  if (src.width > 1600) src = img.copyResize(src, width: 1600);

  // سطوع الورقة: متوسط شريط بعرض 3% على الحواف
  final band = (src.width * 0.03).ceil().clamp(2, 40);
  var sum = 0.0, n = 0;
  for (var y = 0; y < src.height; y++) {
    for (var x = 0; x < src.width; x++) {
      if (x >= band && x < src.width - band && y >= band && y < src.height - band) continue;
      sum += img.getLuminance(src.getPixel(x, y));
      n++;
    }
  }
  final paper = n == 0 ? 255.0 : sum / n;
  final hi = paper - 25; // أفتح من هذا: ورقة
  final lo = paper - 90; // أغمق من هذا: حبر كامل

  final out = img.Image(width: src.width, height: src.height, numChannels: 4);
  var minX = src.width, minY = src.height, maxX = -1, maxY = -1;
  for (var y = 0; y < src.height; y++) {
    for (var x = 0; x < src.width; x++) {
      final p = src.getPixel(x, y);
      final l = img.getLuminance(p);
      final alpha = l >= hi ? 0 : l <= lo ? 255 : (255 * (hi - l) / (hi - lo)).round();
      out.setPixelRgba(x, y, p.r, p.g, p.b, alpha);
      if (alpha > 60) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return null;
  final pad = 12;
  final x0 = (minX - pad).clamp(0, src.width - 1), y0 = (minY - pad).clamp(0, src.height - 1);
  final x1 = (maxX + pad).clamp(0, src.width - 1), y1 = (maxY + pad).clamp(0, src.height - 1);
  var cropped = img.copyCrop(out, x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1);
  if (cropped.width > maxWidth) cropped = img.copyResize(cropped, width: maxWidth);
  return Uint8List.fromList(img.encodePng(cropped));
}
