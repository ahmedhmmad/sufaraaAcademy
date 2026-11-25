import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../home/home_screen.dart' show StudentAvatar;
import 'account_screen.dart';
import 'top_bar.dart';

/// «المزيد» (D158): التقارير، ويومي، والمزامنة، وحسابي، وبطاقة الملف، والخروج؛
/// والأرشيف وأمان الحساب والتوقيع (م-ج)؛ وسجل حضوري وحضور الطلاب والطلبات (م-د، spec/65).
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  static const _roles = {'teacher': 'معلم', 'center_supervisor': 'مشرف مركز'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final p = (me?['profile'] as Map?) ?? const {};
    final roles = ((me?['memberships'] as List?) ?? const []).whereType<Map>().map((m) => _roles[m['role']] ?? '${m['role']}').toSet().join('، ');
    final queued = ref.watch(syncProvider).queued;
    final links = <(IconData, String, String, String)>[
      (Icons.bar_chart_rounded, 'التقارير', 'التقرير الشهري ورصد الاختبارات', '/reports'),
      (Icons.event_available_outlined, 'سجل حضوري', 'حضورك هذا الشهر، وPDF على ورق الأكاديمية', '/my-attendance'),
      (Icons.emoji_events_outlined, 'الإحصائيات', 'الأكثر اجتهاداً وتسميعاً وحفظاً، وPDF وExcel', '/leaderboard'),
      (Icons.fact_check_outlined, 'حضور الطلاب', 'كشف الشهر لحلقتك، وPDF وExcel', '/student-attendance'),
      (Icons.celebration_outlined, 'الأنشطة والتكريم', 'نشاط أو تكريم باعتماد المشرف', '/activities'),
      (Icons.shopping_bag_outlined, 'الطلبات', 'الطلبات الإدارية واحتياجات الحلقة', '/requests'),
      (Icons.shield_outlined, 'أمان الحساب والتوقيع', 'التحقق بخطوتين وإدارة توقيعك', '/security'),
      (Icons.event_note_outlined, 'يومي', 'حلقات اليوم واختيار يوم سابق', '/today'),
      (Icons.sync, 'المزامنة', queued == 0 ? 'كل ما سجّلته أُرسل' : '$queued عمليات بانتظار الإرسال', '/sync'),
      (Icons.person_outline, 'حسابي', 'الدور وكلمة المرور ونسخة التطبيق', '/account'),
    ];
    return Scaffold(
      appBar: const TopBar(subtitle: 'حسابي'),
      body: ListView(padding: const EdgeInsets.fromLTRB(17, 18, 17, 28), children: [
        const PageTitle(kicker: 'إدارة حسابك', title: 'المزيد', description: 'كل أدواتك في مكان واحد'),
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            for (var i = 0; i < links.length; i++)
              InkWell(
                onTap: () => context.push(links[i].$4),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(border: i == links.length - 1 ? null : const Border(bottom: BorderSide(color: Brand.line))),
                  child: Row(children: [
                    IconTile(links[i].$1, gold: true),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(links[i].$2, style: const TextStyle(color: Brand.navy, fontSize: 15, fontWeight: FontWeight.w700)),
                        Text(links[i].$3, style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
                      ]),
                    ),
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
      ]),
    );
  }
}
