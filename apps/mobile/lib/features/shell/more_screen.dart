import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/privacy_policy_link.dart';
import '../circles/open_circle_screen.dart' show openCircleOptionsProvider;
import '../courses/course_requests_screen.dart' show courseRequestCentersProvider;
import '../home/home_screen.dart' show StudentAvatar;
import 'account_screen.dart';
import 'top_bar.dart';

/// «المزيد» (D158): التقارير، والمزامنة، وحسابي، وبطاقة الملف، والخروج؛ وأمان الحساب والتوقيع (م-ج)؛ وحضور الطلاب والطلبات (م-د).
/// D185: حُذفت «سجل حضوري» و«الأنشطة والتكريم» و«يومي»، والعناوين بلا نصوص فرعية.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  static const _roles = {'teacher': 'معلم', 'center_supervisor': 'مشرف مركز'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final p = (me?['profile'] as Map?) ?? const {};
    // التطبيق للمعلم (D185 (7)): دور المعلم وحده
    final roles = ((me?['memberships'] as List?) ?? const []).whereType<Map>().where((m) => m['role'] == 'teacher').map((m) => _roles[m['role']]!).toSet().join('، ');
    final queued = ref.watch(syncProvider).queued;
    // D191: افتتاح حلقة تحفيظ (D186) هنا بدل شاشة الطلاب، لمن يعيد له الخادم مراكز
    final canOpen = ref.watch(openCircleOptionsProvider).value?.isNotEmpty ?? false;
    // D296: طلب فتح دورة لمعلمي الدورات وحدهم (الخادم يعيد لهم مراكزهم)
    final canRequestCourse = ref.watch(courseRequestCentersProvider).value?.isNotEmpty ?? false;
    final links = <(IconData, String, String)>[
      if (canOpen) (Icons.add_circle_outline, 'افتتاح حلقة تحفيظ', '/open-circle'),
      if (canRequestCourse) (Icons.co_present_outlined, 'طلبات فتح الدورات', '/course-requests'),
      (Icons.contact_page_outlined, 'بياناتي', '/my-profile'),
      (Icons.bar_chart_rounded, 'التقارير', '/reports'),
      (Icons.quiz_outlined, 'الاختبارات', '/exams'),
      (Icons.emoji_events_outlined, 'الإحصائيات', '/leaderboard'),
      (Icons.fact_check_outlined, 'حضور الطلاب', '/student-attendance'),
      (Icons.badge_outlined, 'كشف بيانات الطلاب', '/students-roster'),
      (Icons.shopping_bag_outlined, 'الطلبات', '/requests'),
      (Icons.shield_outlined, 'أمان الحساب والتوقيع', '/security'),
      (Icons.sync, queued == 0 ? 'المزامنة' : 'المزامنة ($queued)', '/sync'),
      (Icons.person_outline, 'حسابي', '/account'),
    ];
    return Scaffold(
      appBar: const TopBar(subtitle: 'حسابي'),
      body: ListView(padding: const EdgeInsets.fromLTRB(17, 18, 17, 28), children: [
        const PageTitle(kicker: 'إدارة حسابك', title: 'المزيد'),
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            for (var i = 0; i < links.length; i++)
              InkWell(
                onTap: () => context.push(links[i].$3),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(border: i == links.length - 1 ? null : const Border(bottom: BorderSide(color: Brand.line))),
                  child: Row(children: [
                    IconTile(links[i].$1, gold: true),
                    const SizedBox(width: 12),
                    Expanded(child: Text(links[i].$2, style: const TextStyle(color: Brand.navy, fontSize: 15, fontWeight: FontWeight.w700))),
                    const Icon(Icons.chevron_left, color: Brand.inkMuted),
                  ]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(color: Brand.navy, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            StudentAvatar(p['full_name'] as String? ?? ''),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p['full_name'] as String? ?? '', style: const TextStyle(color: Brand.white, fontSize: 15, fontWeight: FontWeight.w700)),
                if (roles.isNotEmpty) Text(roles, style: TextStyle(color: Brand.white.withValues(alpha: 0.75), fontSize: 12)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => confirmSignOut(context, ref),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            foregroundColor: StatusColors.bad.fg,
            side: const BorderSide(color: Brand.line),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          ),
          child: const Text('تسجيل الخروج', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        const PrivacyPolicyLink(),
      ]),
    );
  }
}
