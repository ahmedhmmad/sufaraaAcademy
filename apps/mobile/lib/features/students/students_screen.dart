import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../today/circle_screen.dart';

/// طلاب حلقات اليوم (من list_circle_day لكل حلقة). تفاصيل «تقدم الطالب» (get_student_progress) شاشة لاحقة.
final _myStudentsProvider = FutureProvider<({bool blocked, List<(Map<String, dynamic>, Map<String, dynamic>)> rows})>((ref) async {
  final day = await ref.watch(teacherDayProvider.future);
  final circles = (day['circles'] as List).cast<Map<String, dynamic>>();
  final results = await Future.wait([for (final c in circles) ref.watch(circleDayProvider(c['id'] as String).future)]);
  final blocked = results.any((r) => r['attendance_required'] == true);
  final rows = [
    for (final r in results)
      for (final s in (r['students'] as List).cast<Map<String, dynamic>>()) (r['circle'] as Map<String, dynamic>, s),
  ];
  return (blocked: blocked && rows.isEmpty, rows: rows);
});

class StudentsScreen extends ConsumerWidget {
  const StudentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_myStudentsProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'طلابي', onAccount: () => context.push('/account'), onBell: () => context.push('/notifications'), bellCount: ref.watch(unreadNotificationsProvider).value ?? 0),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(_myStudentsProvider)),
            data: (d) {
              if (d.blocked) return const AsyncBody.empty('أقرّ حضورك أولاً من «يومي» لتظهر أسماء الطلاب');
              if (d.rows.isEmpty) return const AsyncBody.empty('لا طلاب في حلقات هذا اليوم');
              return RefreshIndicator(
                color: Brand.gold,
                onRefresh: () => ref.refresh(_myStudentsProvider.future),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  SectionHeading(kicker: 'حلقات اليوم', title: 'تقدم الطلاب', trailing: CountBadge('${d.rows.length} طالباً')),
                  const SizedBox(height: 12),
                  for (final (circle, s) in d.rows) _StudentCard(circle: circle, student: s),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _StudentCard extends StatelessWidget {
  const _StudentCard({required this.circle, required this.student});
  final Map<String, dynamic> circle;
  final Map<String, dynamic> student;

  @override
  Widget build(BuildContext context) {
    final p = student['progress'] as Map<String, dynamic>?;
    final pp = student['program_progress'] as Map<String, dynamic>?;
    final type = circle['type'] as String? ?? 'hifz';
    double? ratio;
    if (type == 'course') {
      // الدورة لا تقدّم حفظ فيها (كالويب)
    } else if (p?['current_juz'] != null && (student['program_info'] as Map?)?['measure'] != 'book') {
      final limit = (p!['juz_limit_quarters'] as num?) ?? 80;
      ratio = limit == 0 ? 0 : ((p['quarters_in_current_juz'] as num?) ?? 0) / limit;
    } else if (pp?['percent'] != null) {
      ratio = (pp!['percent'] as num) / 100;
    }
    final name = student['name'] as String? ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        stripe: kindStripe(type),
        onTap: () => context.push('/student/${student['student_id']}',
            extra: <String, String?>{'name': name, 'subtitle': '${programLine(student, circleType: type)} · ${circle['name']}'}),
        child: Row(children: [
          Initials(name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text('${programLine(student, circleType: type)} · ${circle['name']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
              if (ratio != null) ...[const SizedBox(height: 8), GoldProgress(ratio.toDouble())],
            ]),
          ),
        ]),
      ),
    );
  }
}
