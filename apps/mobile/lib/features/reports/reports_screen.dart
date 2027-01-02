import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'monthly_report_screen.dart';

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
      ref.invalidate(monthlyReportsProvider);
      if (mounted) await context.push('/report/${(d['report'] as Map)['id']}');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _building = null);
    }
  }

  List<Widget> _month(DateTime month, {required bool current, required List<Map<String, dynamic>> reports, required List<Map<String, dynamic>> missing}) => [
        _MonthHeader(month, current: current, reports: reports, missing: missing.length),
        const SizedBox(height: 8),
        for (final c in missing)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CardBox(
              color: Brand.goldSoft,
              child: Row(children: [
                Expanded(
                  child: Text('لا تقرير لـ«${c['name']}» في ${arabicMonth(month)}',
                      style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
                ),
                TextButton(
                  onPressed: _building == null ? () => _build(c, month) : null,
                  child: Text(_building == '${c['id']}:${month.month}' ? '...' : 'إنشاء'),
                ),
              ]),
            ),
          ),
        for (final r in reports) _ReportCard(r),
        const SizedBox(height: 12),
      ];

  @override
  Widget build(BuildContext context) {
    final reports = ref.watch(monthlyReportsProvider);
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
              return ref.refresh(monthlyReportsProvider.future);
            },
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Text('التقارير الشهرية', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              ...reports.when(
                loading: () => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
                error: (e, _) => [AsyncBody.error(e, onRetry: () => ref.invalidate(monthlyReportsProvider))],
                data: (list) {
                  final missing = [
                    for (final m in months)
                      for (final c in circles)
                        if (!list.any((r) => r['circle_id'] == c['id'] && '${r['period']}'.startsWith(key(m)))) (circle: c, month: m),
                  ];
                  if (list.isEmpty && missing.isEmpty) return const [AsyncBody.empty('لا تقارير شهرية لحلقاتك بعد')];
                  // كل شهر في قسم بعنوانه، الأحدث أولاً، ومعه ما لم يُنشأ تقريره فيه
                  final keys = {for (final r in list) '${r['period']}'.substring(0, 7), for (final x in missing) key(x.month).substring(0, 7)}.toList()
                    ..sort((a, b) => b.compareTo(a));
                  return [
                    for (final k in keys)
                      ..._month(
                        DateTime.parse('$k-01'),
                        current: k == key(now).substring(0, 7),
                        reports: [for (final r in list) if ('${r['period']}'.startsWith(k)) r],
                        missing: [for (final x in missing) if (key(x.month).startsWith(k)) x.circle],
                      ),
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

/// عنوان الشهر: اسمه، وما بقي على المعلم فيه
class _MonthHeader extends StatelessWidget {
  const _MonthHeader(this.month, {required this.current, required this.reports, required this.missing});
  final DateTime month;
  final bool current;
  final List<Map<String, dynamic>> reports;
  final int missing;

  @override
  Widget build(BuildContext context) {
    final unsent = reports.where((r) => r['status'] != 'approved' && r['submitted_at'] == null).length;
    final hint = current
        ? 'الشهر الجاري، تُرسل تقاريره بعد نهايته'
        : unsent > 0
            ? 'بانتظار إرسالك: $unsent'
            : missing > 0
                ? null
                : reports.every((r) => r['status'] == 'approved')
                    ? 'اعتُمدت كلها'
                    : 'أُرسلت كلها';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        const Icon(Icons.calendar_month_outlined, color: Brand.navy, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(arabicMonth(month), style: const TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800)),
            if (hint != null)
              Text(hint,
                  style: TextStyle(
                      color: !current && unsent > 0 ? Brand.goldText : Brand.inkMuted, fontSize: 13, fontWeight: FontWeight.w500)),
          ]),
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
    final type = r['circle_type'] as String? ?? 'hifz';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        stripe: kindStripe(type),
        onTap: () => context.push('/report/${r['id']}'),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (period != null)
                Text('تقرير ${arabicMonth(period)}', style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w700)),
              Text('${r['circle'] ?? ''}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: state.bg, borderRadius: BorderRadius.circular(99)),
                  child: Text(state.label, style: TextStyle(color: state.fg, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
                KindTag(type),
                if (students is num) Text('عدد الطلاب: $students', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
              ]),
            ]),
          ),
          Icon(approved ? Icons.lock_outline : Icons.chevron_left, color: approved ? Brand.inkMuted : Brand.navy),
        ]),
      ),
    );
  }
}
