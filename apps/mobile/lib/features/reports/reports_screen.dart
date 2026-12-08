import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final _reportsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final list = (await ref.watch(apiProvider).monthlyReports()).cast<Map<String, dynamic>>();
  list.sort((a, b) => '${b['period']}'.compareTo('${a['period']}'));
  return list;
});

/// التقارير: اختبارات بانتظار رصدي (my_exams_to_score)، والتقارير الشهرية لحلقاتي، وإنشاء تقرير الشهر لحلقة لم يُنشأ لها.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String? _building;

  Future<void> _build(Map<String, dynamic> circle) async {
    setState(() => _building = circle['id'] as String);
    try {
      final now = DateTime.now();
      final d = await ref.read(apiProvider).buildMonthlyReport(circle['id'] as String, DateTime(now.year, now.month));
      ref.invalidate(_reportsProvider);
      if (mounted) await context.push('/report/${(d['report'] as Map)['id']}');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _building = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reports = ref.watch(_reportsProvider);
    final exams = ref.watch(examsToScoreProvider);
    final circles = (ref.watch(teacherDayProvider).value?['circles'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final now = DateTime.now();
    final thisMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}-01';

    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'التقارير', onBack: context.canPop() ? () => context.pop() : null, onAccount: () => context.push('/account'), onBell: () => context.push('/notifications'), bellCount: ref.watch(unreadNotificationsProvider).value ?? 0),
        Expanded(
          child: RefreshIndicator(
            color: Brand.gold,
            onRefresh: () async {
              await ref.read(syncProvider.notifier).syncNow(force: true);
              return ref.refresh(_reportsProvider.future);
            },
            child: ListView(padding: const EdgeInsets.all(16), children: [
              // الاختبارات
              if (circles.any((c) => c['type'] == 'hifz'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: PrimaryButton(label: 'اختبار برنامج بلجنة', icon: Icons.add, onPressed: () => context.push('/exam/new')),
                ),
              ...exams.when(
                loading: () => const [SizedBox.shrink()],
                error: (e, _) => [AsyncBody.error(e, onRetry: () => ref.invalidate(examsToScoreProvider))],
                data: (list) => list.isEmpty
                    ? const <Widget>[]
                    : [
                        SectionHeading(kicker: 'بانتظار رصدك', title: 'الاختبارات', trailing: CountBadge('${list.length}')),
                        const SizedBox(height: 10),
                        for (final e in list) _ExamCard(e),
                        const SizedBox(height: 18),
                      ],
              ),
              SectionHeading(kicker: arabicMonth(now), title: 'التقارير الشهرية'),
              const SizedBox(height: 10),
              ...reports.when(
                loading: () => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
                error: (e, _) => [AsyncBody.error(e, onRetry: () => ref.invalidate(_reportsProvider))],
                data: (list) {
                  final missing = circles
                      .where((c) => !list.any((r) => r['circle_id'] == c['id'] && '${r['period']}'.startsWith(thisMonth)))
                      .toList();
                  return [
                    for (final c in missing)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CardBox(
                          color: Brand.goldSoft,
                          child: Row(children: [
                            Expanded(
                              child: Text('لا تقرير لـ«${c['name']}» هذا الشهر',
                                  style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
                            ),
                            TextButton(
                              onPressed: _building == null ? () => _build(c) : null,
                              child: Text(_building == c['id'] ? '...' : 'إنشاء'),
                            ),
                          ]),
                        ),
                      ),
                    if (list.isEmpty && missing.isEmpty) const AsyncBody.empty('لا تقارير شهرية لحلقاتك بعد'),
                    for (final r in list) _ReportCard(r),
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

class _ReportCard extends StatelessWidget {
  const _ReportCard(this.r);
  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final approved = r['status'] == 'approved';
    final students = r['students'];
    final period = parseDate(r['period']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        stripe: kindStripe(r['circle_type'] as String? ?? 'hifz'),
        onTap: () => context.push('/report/${r['id']}'),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: Brand.goldSoft, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.description_outlined, color: Brand.goldText),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: approved ? StatusColors.ok.bg : Brand.goldSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(approved ? 'معتمد' : 'مسودة',
                    style: TextStyle(
                        color: approved ? StatusColors.ok.fg : Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 4),
              Text('${r['circle'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(
                [if (period != null) arabicMonth(period), if (students is num) '$students طالباً'].join(' · '),
                style: const TextStyle(color: Brand.inkMuted, fontSize: 13),
              ),
            ]),
          ),
          Icon(approved ? Icons.lock_outline : Icons.chevron_left, color: approved ? Brand.inkMuted : Brand.navy),
        ]),
      ),
    );
  }
}
