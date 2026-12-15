import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/daily_report.dart';
import 'package:sufaraa_app/core/quran.dart';
import 'package:sufaraa_app/features/today/daily_report_screen.dart';

// بطاقة «تقرير الحلقة اليومي» (D180): الحقول والأعمدة وكل الطلاب، وتُلتقط صورة بعرض 1440.
// DAILY_REPORT_PNG=<مسار> يحفظ الصورة للمعاينة اليدوية.
void main() {
  final q = Quran.parse(File('assets/quran-surahs.json').readAsStringSync());

  setUpAll(() async {
    final loader = FontLoader('Tajawal');
    for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/google_fonts/Tajawal-$w.ttf').readAsBytesSync())));
    }
    await loader.load();
  });

  testWidgets('البطاقة بالحقول والأعمدة وكل الطلاب، وتُلتقط بعرض 1440', (tester) async {
    int idx(int s, int a) => q.index(s, a)!;
    final rows = reportRows(q, [
      {
        'name': 'أحمد وائل الغول',
        'attendance': {'status': 'present', 'note': 'ممتاز'},
        'work': [
          {'kind': 'new_memorization', 'quarters': 4, 'start_idx': idx(18, 1), 'end_idx': idx(18, 15), 'note': null},
          {'kind': 'review', 'quarters': 8, 'start_idx': idx(67, 1), 'end_idx': idx(67, 30), 'note': null},
          {'kind': 'new_assignment', 'quarters': 4, 'start_idx': idx(18, 16), 'end_idx': idx(18, 31), 'note': null},
        ],
      },
      {'name': 'عبدالرحمن كرم الأغا', 'attendance': {'status': 'absent', 'note': null}, 'work': []},
      {'name': 'نعمان عبدالفتاح عاشور', 'attendance': null, 'work': []},
    ]);
    final key = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    await tester.pumpWidget(MaterialApp(
      home: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Tajawal'),
        child: Align(
          alignment: Alignment.topCenter,
          child: RepaintBoundary(
            key: key,
            child: ReportCard(circle: 'حلقة الفجر', center: 'مركز النور', teacher: 'عبدالله السالم', date: '2026-11-26', course: false, rows: rows),
          ),
        ),
      ),
    ));
    await tester.runAsync(() => precacheImage(const AssetImage('assets/logo-224.webp'), tester.element(find.byType(ReportCard))));
    await tester.pumpAndSettle();

    for (final t in ['تقرير الحلقة اليومي', 'اسم المركز: ', 'مركز النور', 'اسم المحفظ: ', 'الخميس', '26/11/2026', 'الحفظ المنجز', 'المراجعة', 'الواجب الجديد', 'ملاحظات المحفظ',
      'الكهف من 1 إلى 15', 'الملك من 1 إلى 30', 'الكهف من 16 إلى 31', 'ممتاز', 'غائب', 'لم يُسجَّل', 'عدد الطلاب: 3']) {
      final nb = t.replaceAllMapped(RegExp(r'(من|إلى|صفحة) (\d+)'), (m) => '${m[1]} ${m[2]}');
      expect(find.textContaining(nb, findRichText: true), findsWidgets, reason: t);
    }

    final png = await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1440 / ReportCard.width);
      expect(image.width, 1440);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    final out = Platform.environment['DAILY_REPORT_PNG'];
    if (out != null) File(out).writeAsBytesSync(png!);
  });
}
