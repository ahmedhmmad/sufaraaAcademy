// الإحصائيات في التطبيق كالويب (D163): الأقسام الستة بأوائلها، وأزرار التنزيل والإرسال
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/features/reports/leaderboard_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

void main() {
  testWidgets('الأوائل: الأكثر اجتهاداً وحفظاً بالترتيب، وفارغ بلا بيانات', (t) async {
    t.view.physicalSize = const Size(860, 4000);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(ProviderScope(
      overrides: [
        hifzProgramsProvider.overrideWith((ref) async => [{'code': 'hifz', 'name': 'تحفيظ'}]),
        leaderboardProvider.overrideWith((ref, key) async => {
              'circles': [{'id': 'c1', 'name': 'حلقة أم الدرداء'}, {'id': 'c2', 'name': 'حلقة الزهراء'}],
            'circle': 'c1',
            'rows': [
                {'student_id': 's1', 'name': 'سلسبيل', 'center': 'مركز أم الدرداء', 'score': 40.5, 'sessions': 9, 'new_pages': 12, 'review_pages': 20, 'reading_pages': 0, 'tathbeet_pages': 0},
                {'student_id': 's2', 'name': 'آية', 'center': 'مركز أم الدرداء', 'score': 55, 'sessions': 7, 'new_pages': 3, 'review_pages': 0, 'reading_pages': 0, 'tathbeet_pages': 0},
              ],
            }),
      ],
      child: MaterialApp(
        theme: ThemeData(scaffoldBackgroundColor: Brand.paper),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: const LeaderboardScreen(),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('الأكثر اجتهاداً'), findsOneWidget);
    expect(find.text('55 نقطة'), findsOneWidget);
    expect(find.text('40.5 نقطة'), findsOneWidget);
    expect(find.text('12 صفحة'), findsOneWidget);
    expect(find.text('لا بيانات في هذه الفترة.'), findsNWidgets(2));
    expect(find.text('إرسال Excel'), findsOneWidget);
    expect(find.text('حلقة أم الدرداء'), findsOneWidget); // D165: لوحة حلقة المعلم
  });
}
