import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/features/reports/program_exam_create_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

Widget _app(Widget child) => MaterialApp(
      theme: ThemeData(scaffoldBackgroundColor: Brand.paper, colorScheme: ColorScheme.fromSeed(seedColor: Brand.navy)),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: child),
    );

Future<Map<String, dynamic>> _options(String id) async => {
      'circle': {'id': id, 'programs': ['a', 'b'], 'default_program': null},
      'students': [
        {'student_id': 's1', 'name': 'أحمد', 'program': 'a'},
        {'student_id': 's2', 'name': 'بلال', 'program': 'a'},
      ],
      'teachers': [
        {'user_id': 't1', 'name': 'معلم أول'},
      ],
    };

ProgramExamCreateForm _form({bool offline = false, List<ProgramExamArgs>? sent}) => ProgramExamCreateForm(
      circles: const [
        {'id': 'c1', 'name': 'حلقة الفجر'},
      ],
      offline: offline,
      programName: const {'a': 'القراءة', 'b': 'التثبيت'},
      today: DateTime(2026, 12, 8),
      loadOptions: _options,
      create: (a) async {
        sent?.add(a);
        return {'id': 'e1'};
      },
      onCreated: (_) {},
    );

Future<void> _tapCreate(WidgetTester t) async {
  await t.scrollUntilVisible(find.text('إنشاء الاختبار'), 300, scrollable: find.byType(Scrollable).first);
  await t.tap(find.text('إنشاء الاختبار'));
  await t.pump();
}

void main() {
  testWidgets('بلا اتصال: رسالة «يحتاج اتصالاً» ولا نموذج', (t) async {
    await t.pumpWidget(_app(_form(offline: true)));
    expect(find.textContaining('يحتاج اتصالاً'), findsOneWidget);
    expect(find.text('إنشاء الاختبار'), findsNothing);
  });

  testWidgets('التحقق بترتيب الويب: العنوان ثم الحلقة ثم المختبَرون ثم اللجنة', (t) async {
    final sent = <ProgramExamArgs>[];
    await t.pumpWidget(_app(_form(sent: sent)));
    await t.tap(find.text('إنشاء الاختبار'));
    await t.pump();
    expect(find.text('أكمل: عنوان الاختبار'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'اختبار نهاية البرنامج');
    await t.tap(find.text('إنشاء الاختبار'));
    await t.pump();
    expect(find.text('أكمل: الحلقة'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('circle')));
    await t.pumpAndSettle();
    await t.tap(find.text('حلقة الفجر').last);
    await t.pumpAndSettle();

    await _tapCreate(t);
    expect(find.text('اختر طالباً واحداً على الأقل'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('cand-s1')));
    await t.pump();
    await _tapCreate(t);
    expect(find.text('حدّد البرنامج التالي لكل طالب مختار'), findsOneWidget);
    expect(sent, isEmpty);
  });
}
