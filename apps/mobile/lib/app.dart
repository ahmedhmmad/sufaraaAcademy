import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/auth/login_screen.dart';
import 'features/messages/conversation_screen.dart';
import 'features/messages/messages_screen.dart';
import 'features/messages/notifications_screen.dart';
import 'features/reports/exam_sheet_screen.dart';
import 'features/reports/monthly_report_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/shell/account_screen.dart';
import 'features/shell/shell.dart';
import 'features/shell/sync_screen.dart';
import 'features/students/student_progress_screen.dart';
import 'features/students/students_screen.dart';
import 'features/today/circle_screen.dart';
import 'features/today/today_screen.dart';
import 'features/today/work_screen.dart';
import 'theme/theme.dart';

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
  initialLocation: '/today',
  refreshListenable: _AuthListenable(),
  redirect: (context, state) {
    final signedIn = Supabase.instance.client.auth.currentSession != null;
    final atLogin = state.matchedLocation == '/login';
    if (!signedIn) return atLogin ? null : '/login';
    if (atLogin) return '/today';
    return null;
  },
  routes: [
    GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
    GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
    GoRoute(path: '/account', builder: (_, _) => const AccountScreen()),
    GoRoute(path: '/sync', builder: (_, _) => const SyncScreen()),
    GoRoute(
      path: '/student/:id',
      builder: (_, s) {
        final extra = s.extra as Map<String, String?>?;
        return StudentProgressScreen(studentId: s.pathParameters['id']!, name: extra?['name'], subtitle: extra?['subtitle']);
      },
    ),
    GoRoute(path: '/conversation/:id', builder: (_, s) => ConversationScreen(id: s.pathParameters['id']!)),
    GoRoute(path: '/report/:id', builder: (_, s) => MonthlyReportScreen(id: s.pathParameters['id']!)),
    GoRoute(path: '/exam/:id', builder: (_, s) => ExamSheetScreen(id: s.pathParameters['id']!)),
    GoRoute(
      path: '/circle/:id',
      builder: (_, s) => CircleScreen(circleId: s.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'work/:student',
          builder: (_, s) => WorkScreen(circleId: s.pathParameters['id']!, studentId: s.pathParameters['student']!),
        ),
      ],
    ),
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [GoRoute(path: '/today', builder: (_, _) => const TodayScreen())]),
        StatefulShellBranch(routes: [GoRoute(path: '/students', builder: (_, _) => const StudentsScreen())]),
        StatefulShellBranch(routes: [GoRoute(path: '/reports', builder: (_, _) => const ReportsScreen())]),
        StatefulShellBranch(routes: [GoRoute(path: '/messages', builder: (_, _) => const MessagesScreen())]),
      ],
    ),
  ],
);

class SufaraaApp extends StatelessWidget {
  const SufaraaApp({super.key});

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
        routerConfig: _router,
      );
}
