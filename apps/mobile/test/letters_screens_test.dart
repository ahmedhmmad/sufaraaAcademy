// شاشات م-ج (D158): المراسلات بتبويبيها، والأرشيف، والكتاب ومحرره
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/features/letters/archive_screen.dart';
import 'package:sufaraa_app/features/letters/letter_editor_screen.dart';
import 'package:sufaraa_app/features/letters/letter_screen.dart';
import 'package:sufaraa_app/features/messages/messages_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

final _me = {'profile': {'full_name': 'إسلام عمر', 'gender': 'm'}, 'memberships': []};
final _convs = [
  {'id': 'v1', 'subject': 'تحديث موعد الحلقة الأسبوعية', 'last_body': 'تم تعديل موعد حلقة يوم الخميس إلى الساعة التاسعة صباحاً.', 'last_sender': 'إدارة مركز أم الدرداء', 'last_message_at': '2026-11-23T08:00:00Z', 'unread': 1},
  {'id': 'v2', 'subject': null, 'participants': ['مشرف المركز'], 'last_body': 'جزاك الله خيراً', 'last_sender': 'إسلام عمر', 'last_message_at': '2026-11-20T08:00:00Z', 'unread': 0},
];
final _letters = {
  'items': [
    {'id': 'l1', 'kind': 'circular', 'title': 'تعميم خطة الحفظ لشهر ديسمبر', 'subject': 'بشأن تحديث أهداف الطلاب', 'status': 'issued', 'ref_number': 'SQ/2026/114', 'issued_on': '2026-11-22', 'creator': 'الإدارة الأكاديمية', 'to_me': true, 'my_read_at': null, 'signers': []},
    {'id': 'l2', 'kind': 'letter', 'title': 'كتاب إلى مشرف المركز', 'subject': 'بشأن طالب', 'status': 'draft', 'created_at': '2026-11-23T08:00:00Z', 'creator': 'إسلام عمر', 'my_signature_pending': true, 'signers': []},
  ],
  'has_more': false,
};
final _draft = {
  'id': 'l2', 'kind': 'letter', 'title': 'كتاب إلى مشرف المركز', 'subject': 'بشأن الطالبة آية أحمد', 'status': 'draft', 'access': 'manage', 'my_signature_pending': true,
  'addressee': 'الأخ الفاضل/ مشرف مركز أم الدرداء', 'greeting': 'السلام عليكم ورحمة الله وبركاته، وبعد:',
  'body': [
    {'t': 'p', 'x': 'أرجو التكرم بالنظر في طلب نقل الطالبة **آية أحمد** إلى حلقة المساء.'},
    {'t': 'h', 'x': 'أولًا: الأسباب'},
    {'t': 'li', 'x': 'ظروف دراسية.'},
    {'t': 'li', 'x': 'قرب السكن.'},
    {'t': 'tbl', 'rows': [['الاسم', 'الحلقة'], ['آية أحمد', 'حلقة الصباح']]},
  ],
  'closing': 'شاكرين لكم حسن تعاونكم.', 'issuer_line': 'معلم حلقة أم الدرداء',
  'signers': [{'user_id': 'u1', 'name': 'إسلام عمر', 'title': 'المعلم', 'signed_at': null}],
};

Widget _app(Widget child) => ProviderScope(
      overrides: [
        meProvider.overrideWith((ref) async => _me),
        unreadNotificationsProvider.overrideWith((ref) async => 0),
        conversationsProvider.overrideWith((ref) async => _convs),
        lettersCountsProvider.overrideWith((ref) async => {'can_write': true, 'hierarchy_only': true, 'inbox_unread': 1, 'to_sign': 1}),
        lettersPageProvider('inbox').overrideWith((ref) async => _letters),
        letterProvider('l2').overrideWith((ref) async => _draft),
        signerOptionsProvider.overrideWith((ref) async => [{'id': 'u1', 'name': 'إسلام عمر', 'title': 'المعلم', 'has_signature': false}]),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(scaffoldBackgroundColor: Brand.paper, colorScheme: ColorScheme.fromSeed(seedColor: Brand.navy)),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: child,
      ),
    );

void main() {
  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(860, 4400);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(_app(w));
    await t.pumpAndSettle();
  }

  testWidgets('المراسلات: الواردة كل المحادثات وغير المقروء أولاً (لا تختفي بالرد)، والمرسلة ما آخره منك', (t) async {
    await pump(t, const MessagesScreen());
    expect(find.text('تحديث موعد الحلقة الأسبوعية'), findsOneWidget);
    expect(find.text('جزاك الله خيراً'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('تحديث موعد الحلقة الأسبوعية')).dy < t.getTopLeft(find.text('جزاك الله خيراً')).dy,
      isTrue,
      reason: 'غير المقروء أولاً',
    );
    await t.tap(find.text('المرسلة'));
    await t.pumpAndSettle();
    expect(find.text('جزاك الله خيراً'), findsOneWidget);
    expect(find.text('تحديث موعد الحلقة الأسبوعية'), findsNothing);
    expect(find.text('رسالة جديدة'), findsOneWidget);
  });

  testWidgets('الأرشيف: التبويبات بأعدادها، وزر «كتاب جديد» لمن يكتب، وتنبيه التسلسل', (t) async {
    await pump(t, const ArchiveScreen());
    expect(find.text('الوارد (1)'), findsOneWidget);
    expect(find.text('المسودات (1)'), findsOneWidget);
    expect(find.text('كتاب جديد'), findsOneWidget);
    expect(find.text('بانتظار توقيعك'), findsOneWidget);
    expect(find.textContaining('بالتسلسل الإداري'), findsOneWidget);
  });

  testWidgets('المسودة: النص من كتله، والاعتماد والإصدار والتعديل', (t) async {
    await pump(t, const LetterScreen(id: 'l2'));
    expect(find.text('أولًا: الأسباب'), findsOneWidget);
    expect(find.text('الحلقة'), findsOneWidget);
    for (final x in ['اعتماد وتوقيع', 'إصدار PDF مختوم', 'تعديل', 'حذف']) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
  });

  testWidgets('المحرر: النص كما كُتب، والموقّع أنت وحدك', (t) async {
    await pump(t, const LetterEditorScreen(id: 'l2'));
    expect(find.text('إسلام عمر'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.textContaining('- ظروف دراسية.'), findsOneWidget);
  });
}
