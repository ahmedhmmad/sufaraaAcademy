// تعديل عمل مرصود من التطبيق (PR #194): النموذج يعيد التعديل، فلا «يفشل» الحفظ قبل أن يصل للطابور.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/quran.dart';
import 'package:sufaraa_app/core/work_void.dart';
import 'package:sufaraa_app/features/today/work_screen.dart';

Future<WorkEdit?> _open(WidgetTester t, Map<String, dynamic> w, {int? bookPages, Future<void> Function()? act}) async {
  WorkEdit? out;
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (c) => Scaffold(
        body: TextButton(
          onPressed: () async => out = await showDialog<WorkEdit>(context: c, builder: (_) => EditWorkDialog(w: w, bookPages: bookPages)),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
  if (act != null) await act();
  await t.tap(find.text('حفظ التعديل'));
  await t.pumpAndSettle();
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Quran.load);

  testWidgets('مراجعة بموضعها: الحفظ دون تغيير يعيد التعديل نفسه', (t) async {
    final q = Quran.instance;
    final e = await _open(t, {'id': 'w1', 'version': 1, 'kind': 'review', 'quarters': 8, 'start_idx': q.index(2, 1), 'end_idx': q.index(2, 10), 'note': 'جيد'});
    expect(e, isNotNull);
    expect(e!.quarters, 8);
    expect([e.start, e.end], [q.index(2, 1), q.index(2, 10)]);
    expect(e.note, 'جيد');
  });

  testWidgets('تغيير عدد الصفحات يُعاد في التعديل', (t) async {
    final q = Quran.instance;
    final e = await _open(t, {'id': 'w1', 'version': 1, 'kind': 'new_memorization', 'quarters': 4, 'start_idx': q.index(2, 1), 'end_idx': q.index(2, 5)},
        act: () async {
      await t.enterText(find.widgetWithText(TextField, 'عدد الصفحات'), '2');
      await t.pump();
    });
    expect(e?.quarters, 8);
  });

  testWidgets('قراءة من كتاب: من صفحة إلى صفحة', (t) async {
    final e = await _open(t, {'id': 'w2', 'version': 1, 'kind': 'reading', 'quarters': 12, 'start_idx': 4, 'end_idx': 6}, bookPages: 100);
    expect([e?.start, e?.end, e?.quarters], [4, 6, 12.0]);
  });
}
