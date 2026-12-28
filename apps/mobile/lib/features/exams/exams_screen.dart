import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'course_exam_screens.dart';

/// الاختبارات (من «المزيد»): إنشاء اختبار برنامج بلجنة، والاختبارات بانتظار رصدي (my_exams_to_score).
class ExamsScreen extends ConsumerWidget {
  const ExamsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exams = ref.watch(examsToScoreProvider);
    final courses = ref.watch(myCoursesProvider);
    final courseExams = ref.watch(courseExamsProvider);
    // اختبارات الدورات في قسمها بحالاتها؛ وبلا اتصال تبقى في «بانتظار رصدك»
    final listed = {for (final e in courseExams.value ?? const <Map<String, dynamic>>[]) e['id']};
    final circles = (ref.watch(teacherDayProvider).value?['circles'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'الاختبارات', onBack: context.canPop() ? () => context.pop() : null, onAccount: () => context.push('/account'), onBell: () => context.push('/notifications'), bellCount: ref.watch(unreadNotificationsProvider).value ?? 0),
        Expanded(
          child: RefreshIndicator(
            color: Brand.gold,
            onRefresh: () async {
              await ref.read(syncProvider.notifier).syncNow(force: true);
              ref.invalidate(examsToScoreProvider);
              ref.invalidate(courseExamsProvider);
            },
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (circles.any((c) => c['type'] == 'hifz'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: PrimaryButton(label: 'اختبار برنامج بلجنة', icon: Icons.add, onPressed: () => context.push('/exam/new')),
                ),
              if (courses.isNotEmpty) ...[
                PrimaryButton(label: 'اختبار دورة جديد', icon: Icons.add, onPressed: () => context.push('/course-exam/new')),
                const SizedBox(height: 14),
              ],
              if (listed.isNotEmpty) ...[
                SectionHeading(kicker: 'دوراتك', title: 'اختبارات الدورات', trailing: CountBadge('${listed.length}')),
                const SizedBox(height: 10),
                for (final e in courseExams.value!) CourseExamCard(e),
                const SizedBox(height: 14),
              ],
              ...exams.when(
                loading: () => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
                error: (e, _) => [AsyncBody.error(e, onRetry: () => ref.invalidate(examsToScoreProvider))],
                data: (all) {
                  final list = all.where((e) => !listed.contains(e['id'])).toList();
                  return list.isEmpty
                    ? <Widget>[if (listed.isEmpty) const AsyncBody.empty('لا اختبارات بانتظار رصدك')]
                    : [
                        SectionHeading(kicker: 'بانتظار رصدك', title: 'الاختبارات', trailing: CountBadge('${list.length}')),
                        const SizedBox(height: 10),
                        for (final e in list) _ExamCard(e),
                      ];
                },
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard(this.e);
  final Map<String, dynamic> e;

  @override
  Widget build(BuildContext context) {
    final circle = e['circle'] as Map<String, dynamic>?;
    final at = parseDate(e['scheduled_at'])?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        stripe: circle == null ? null : kindStripe(circle['type'] as String? ?? 'hifz'),
        onTap: () => context.push('/exam/${e['id']}'),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.emoji_events_outlined, color: Brand.navy),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e['title'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(
                [
                  if (at != null) arabicDay(at),
                  if (circle != null) circle['name'],
                  'رُصد ${e['scored']} من ${e['candidates']}',
                ].join(' · '),
                style: const TextStyle(color: Brand.inkMuted, fontSize: 13),
              ),
            ]),
          ),
          const Icon(Icons.chevron_left, color: Brand.navy),
        ]),
      ),
    );
  }
}
