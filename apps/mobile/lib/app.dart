import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/profile_gate.dart';
import 'features/auth/login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/letters/archive_screen.dart';
import 'features/letters/letter_editor_screen.dart';
import 'features/letters/letter_screen.dart';
import 'features/messages/compose_screen.dart';
import 'features/messages/conversation_screen.dart';
import 'features/messages/messages_screen.dart';
import 'features/messages/notifications_screen.dart';
import 'features/reports/exam_sheet_screen.dart';
import 'features/courses/course_requests_screen.dart';
import 'features/exams/course_exam_screens.dart';
import 'features/exams/exams_screen.dart';
import 'features/reports/program_exam_create_screen.dart';
import 'features/reports/monthly_report_screen.dart';
import 'features/reports/report_table_screen.dart';
import 'features/reports/leaderboard_screen.dart';
import 'features/requests/requests_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/profile/my_profile_screen.dart';
import 'features/shell/account_screen.dart';
import 'features/shell/more_screen.dart';
import 'features/shell/password_screen.dart';
import 'features/shell/security_screen.dart';
import 'features/shell/shell.dart';
import 'features/shell/sync_screen.dart';
import 'features/circles/open_circle_screen.dart';
import 'features/students/student_form_screen.dart';
import 'features/students/student_progress_screen.dart';
import 'features/students/student_screen.dart';
import 'features/students/students_screen.dart';
import 'features/students/transfer_screen.dart';
import 'features/today/circle_screen.dart';
import 'features/today/daily_report_screen.dart';
import 'features/today/today_screen.dart';
import 'features/today/work_screen.dart';
import 'theme/theme.dart';

/// للحساب عامل تحقق مؤكَّد والجلسة لم تدخل به بعد (aal1 والتالي aal2)
bool mfaPending(GoTrueClient auth) {
  final aal = auth.mfa.getAuthenticatorAssuranceLevel();
  return aal.nextLevel == AuthenticatorAssuranceLevels.aal2 && aal.currentLevel != AuthenticatorAssuranceLevels.aal2;
}

/// حساب عليه تغيير كلمة المرور (مؤقتة أو أُعيد تعيينها): يبقى في شاشة الدخول حتى يغيّرها
final passwordChangePending = ValueNotifier<bool>(false);

/// دخول جارٍ في شاشة الدخول: التوجيه ينتظر فحص الحساب (تغيير الكلمة والتحقق) قبل فتح الرئيسية
final loginInProgress = ValueNotifier<bool>(false);

/// يعيد تقييم التوجيه عند تغيّر الجلسة.
class _AuthListenable extends ChangeNotifier {
  _AuthListenable() {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((_) => notifyListeners());
  }
  late final StreamSubscription<AuthState> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final _router = GoRouter(
  initialLocation: '/home',
  refreshListenable: Listenable.merge([_AuthListenable(), passwordChangePending, loginInProgress, profilePendingFor]),
  redirect: (context, state) {
    final auth = Supabase.instance.client.auth;
    final atLogin = state.matchedLocation == '/login';
    // جلسة تنتظر رمز التحقق بخطوتين (D158 م-ج) تبقى في شاشة الدخول حتى يُدخل الرمز
    if (auth.currentSession == null || mfaPending(auth) || passwordChangePending.value || (loginInProgress.value && atLogin)) return atLogin ? null : '/login';
    if (atLogin) return '/home';
    // D277: المعلم الذي لم يحدّث بياناته لا يفتح شاشة أخرى
    return profileGateRedirect(uid: auth.currentUser?.id, pendingFor: profilePendingFor.value, location: state.matchedLocation);
  },
  routes: [
    GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
    GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
    GoRoute(path: '/account', builder: (_, _) => const AccountScreen()),
    GoRoute(path: '/complete-profile', builder: (_, _) => const MyProfileScreen(gate: true)),
    GoRoute(path: '/my-profile', builder: (_, _) => const MyProfileScreen()),
    GoRoute(path: '/account/password', builder: (_, _) => const PasswordScreen()),
    GoRoute(path: '/sync', builder: (_, _) => const SyncScreen()),
    // «يومي» والتقارير صارا من الرئيسية و«المزيد» (D158)
    GoRoute(path: '/today', builder: (_, _) => const TodayScreen()),
    GoRoute(path: '/reports', builder: (_, _) => const ReportsScreen()),
    // الطالب (D158 م-ب): الإضافة، والصفحة ببطاقاتها، وسجل التقدم، والتعديل، والنقل
    GoRoute(path: '/student/new', builder: (_, s) => StudentFormScreen(circleId: s.uri.queryParameters['circle'])),
    GoRoute(path: '/open-circle', builder: (_, _) => const OpenCircleScreen()),
    GoRoute(
      path: '/student/:id',
      builder: (_, s) => StudentScreen(studentId: s.pathParameters['id']!, name: (s.extra as Map<String, String?>?)?['name']),
      routes: [
        GoRoute(
          path: 'progress',
          builder: (_, s) {
            final extra = s.extra as Map<String, String?>?;
            return StudentProgressScreen(studentId: s.pathParameters['id']!, name: extra?['name'], subtitle: extra?['subtitle']);
          },
        ),
        GoRoute(path: 'edit', builder: (_, s) => StudentFormScreen(studentId: s.pathParameters['id']!)),
        GoRoute(path: 'transfer', builder: (_, s) => TransferScreen(studentId: s.pathParameters['id']!)),
      ],
    ),
    // المراسلات والأرشيف والأمان (D158 م-ج)
    GoRoute(path: '/messages', builder: (_, _) => const MessagesScreen()),
    GoRoute(path: '/messages/new', builder: (_, _) => const ComposeScreen()),
    GoRoute(path: '/letters', builder: (_, _) => const ArchiveScreen()),
    GoRoute(path: '/letters/new', builder: (_, _) => const LetterEditorScreen()),
    GoRoute(
      path: '/letters/:id',
      builder: (_, s) => LetterScreen(id: s.pathParameters['id']!),
      routes: [GoRoute(path: 'edit', builder: (_, s) => LetterEditorScreen(id: s.pathParameters['id']!))],
    ),
    GoRoute(path: '/security', builder: (_, _) => const SecurityScreen()),
    // التقارير الجدولية والطلبات (D158 م-د)
    GoRoute(path: '/leaderboard', builder: (_, _) => const LeaderboardScreen()),
    GoRoute(path: '/student-attendance', builder: (_, _) => const ReportTableScreen(reportKey: 'student-attendance', title: 'حضور الطلاب')),
    GoRoute(path: '/students-roster', builder: (_, _) => const ReportTableScreen(reportKey: 'students-roster', title: 'كشف بيانات الطلاب')),
    GoRoute(path: '/requests', builder: (_, _) => const RequestsScreen()),
    GoRoute(path: '/requests/new', builder: (_, _) => const RequestFormScreen()),
    GoRoute(
      path: '/requests/:id',
      builder: (_, s) => RequestDetailScreen(id: s.pathParameters['id']!),
      routes: [GoRoute(path: 'edit', builder: (_, s) => RequestFormScreen(id: s.pathParameters['id']!))],
    ),
    GoRoute(path: '/conversation/:id', builder: (_, s) => ConversationScreen(id: s.pathParameters['id']!)),
    GoRoute(path: '/report/:id', builder: (_, s) => MonthlyReportScreen(id: s.pathParameters['id']!)),
    GoRoute(path: '/exam/new', builder: (_, _) => const ProgramExamCreateScreen()),
    // الدورات (D296): طلب الفتح واختبار الدورة
    GoRoute(path: '/course-requests', builder: (_, _) => const CourseRequestsScreen()),
    GoRoute(path: '/course-requests/new', builder: (_, _) => const CourseRequestFormScreen()),
    GoRoute(
      path: '/course-requests/:id',
      builder: (_, s) => CourseRequestScreen(id: s.pathParameters['id']!),
      routes: [GoRoute(path: 'edit', builder: (_, s) => CourseRequestFormScreen(id: s.pathParameters['id']!))],
    ),
    GoRoute(path: '/course-exam/new', builder: (_, _) => const CourseExamCreateScreen()),
    GoRoute(path: '/course-exam/:id', builder: (_, s) => CourseExamScreen(id: s.pathParameters['id']!)),
    GoRoute(path: '/exams', builder: (_, _) => const ExamsScreen()),
    GoRoute(path: '/exam/:id', builder: (_, s) => ExamSheetScreen(id: s.pathParameters['id']!)),
    GoRoute(
      path: '/circle/:id',
      builder: (_, s) => CircleScreen(circleId: s.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'work/:student',
          builder: (_, s) => WorkScreen(circleId: s.pathParameters['id']!, studentId: s.pathParameters['student']!),
        ),
        GoRoute(path: 'report', builder: (_, s) => DailyReportScreen(circleId: s.pathParameters['id']!)),
      ],
    ),
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const HomeScreen())]),
        // الترتيب (D185): الرئيسية، الطلاب، الأرشيف، المزيد
        StatefulShellBranch(routes: [
          GoRoute(path: '/students', builder: (_, s) => StudentsScreen(filter: s.uri.queryParameters['filter'])),
        ]),
        StatefulShellBranch(routes: [GoRoute(path: '/archive', builder: (_, _) => const ArchiveScreen(embedded: true))]),
        StatefulShellBranch(routes: [GoRoute(path: '/more', builder: (_, _) => const MoreScreen())]),
      ],
    ),
  ],
);

class SufaraaApp extends StatelessWidget {
  const SufaraaApp({super.key,this.banner});
  final Widget? banner;

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'سفراء القرآن',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (_,child)=>Column(children:[?banner,Expanded(child:child!)]),
        routerConfig: _router,
      );
}
