import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'monthly_report_screen.dart';

final _reportsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final list = (await ref.watch(apiProvider).monthlyReports()).cast<Map<String, dynamic>>();
  list.sort((a, b) => '${b['period']}'.compareTo('${a['period']}'));
  return list;
});

/// التقارير: التقارير الشهرية لحلقاتي، وإنشاء تقرير الشهر لحلقة لم يُنشأ لها.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String? _building;

  Future<void> _build(Map<String, dynamic> circle, DateTime month) async {
    setState(() => _building = '${circle['id']}:${month.month}');
    try {
      final d = await ref.read(apiProvider).buildMonthlyReport(circle['id'] as String, month);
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
    final circles = (ref.watch(teacherDayProvider).value?['circles'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final now = DateTime.now();
    // spec/141: الشهر المنتهي أولاً؛ كان التطبيق ينشئ تقرير الشهر الجاري وحده
    final months = [DateTime(now.year, now.month - 1), DateTime(now.year, now.month)];
    String key(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}-01';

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
              SectionHeading(kicker: arabicMonth(now), title: 'التقارير الشهرية'),
              const SizedBox(height: 10),
              ...reports.when(
                loading: () => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
                error: (e, _) => [AsyncBody.error(e, onRetry: () => ref.invalidate(_reportsProvider))],
                data: (list) {
                  final missing = [
                    for (final m in months)
                      for (final c in circles)
                        if (!list.any((r) => r['circle_id'] == c['id'] && '${r['period']}'.startsWith(key(m)))) (circle: c, month: m),
                  ];
                  return [
                    for (final x in missing)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CardBox(
                          color: Brand.goldSoft,
                          child: Row(children: [
                            Expanded(
                              child: Text('لا تقرير لـ«${x.circle['name']}» في ${arabicMonth(x.month)}',
                                  style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
                            ),
                            TextButton(
                              onPressed: _building == null ? () => _build(x.circle, x.month) : null,
                              child: Text(_building == '${x.circle['id']}:${x.month.month}' ? '...' : 'إنشاء'),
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

class _ReportCard extends StatelessWidget {
  const _ReportCard(this.r);
  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final approved = r['status'] == 'approved';
    final state = reportState(r);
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
                  color: state.bg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(state.label, style: TextStyle(color: state.fg, fontSize: 12, fontWeight: FontWeight.w700)),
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
