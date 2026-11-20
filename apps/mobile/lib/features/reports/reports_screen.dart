import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final _reportsProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) async => (await ref.watch(apiProvider).monthlyReports()).cast<Map<String, dynamic>>(),
);

/// التقارير الشهرية لحلقات المعلم. التعديل (الملخص والملاحظات) ورصد الاختبارات شاشتان لاحقتان (50 §حالة التنفيذ).
class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_reportsProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'التقارير', onBell: () => context.push('/notifications'), bellCount: ref.watch(unreadNotificationsProvider).value ?? 0),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(_reportsProvider)),
            data: (reports) => RefreshIndicator(
              color: Brand.gold,
              onRefresh: () => ref.refresh(_reportsProvider.future),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                SectionHeading(kicker: arabicMonth(DateTime.now()), title: 'تقارير هذا الشهر'),
                const SizedBox(height: 12),
                if (reports.isEmpty) const AsyncBody.empty('لا تقارير شهرية لحلقاتك بعد'),
                for (final r in reports) _ReportCard(r),
                const SizedBox(height: 8),
                const Text('تعديل الملخص وملاحظات الطلاب ورصد الاختبارات من موقع الأكاديمية حالياً',
                    textAlign: TextAlign.center, style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
              ]),
            ),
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
    final students = r['students'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        stripe: kindStripe(r['circle_type'] as String? ?? 'hifz'),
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
              Text('التقرير الشهري · ${r['circle'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              if (students is num) Text('$students طالباً', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
          if (approved) const Icon(Icons.lock_outline, color: Brand.inkMuted, size: 18),
        ]),
      ),
    );
  }
}
