import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/quran.dart';
import '../../data/api.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final _progressProvider = FutureProvider.family<Map<String, dynamic>, String>(
  (ref, id) => ref.watch(apiProvider).studentProgress(id),
);

/// «تقدم الطالب» (50 §6-5، والبرومبت 2-ج): خريطة الأجزاء، وأرقام آخر 7 أيام، والواجبات المفتوحة، وسجل الأعمال بمؤشر.
class StudentProgressScreen extends ConsumerStatefulWidget {
  const StudentProgressScreen({super.key, required this.studentId, this.name, this.subtitle});
  final String studentId;
  final String? name;
  final String? subtitle;

  @override
  ConsumerState<StudentProgressScreen> createState() => _StudentProgressScreenState();
}

class _StudentProgressScreenState extends ConsumerState<StudentProgressScreen> {
  final List<Map<String, dynamic>> _works = [];
  String? _cursor;
  bool _loadingMore = false;
  bool _done = false;
  Object? _worksError;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (_loadingMore || _done) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ref.read(apiProvider).studentWork(widget.studentId, cursor: _cursor);
      final items = (page['items'] as List).cast<Map<String, dynamic>>();
      setState(() {
        _works.addAll(items);
        _cursor = page['next_cursor'] as String?;
        _done = _cursor == null;
        _worksError = null;
      });
    } catch (e) {
      setState(() => _worksError = e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(_progressProvider(widget.studentId));
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'تقدم الطالب', onBack: () => context.pop()),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(_progressProvider(widget.studentId))),
            data: (d) => NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _more();
                return false;
              },
              child: ListView(padding: const EdgeInsets.all(16), children: [
                _header(),
                const SizedBox(height: 14),
                _JuzMap(
                  progress: d['progress'] as Map<String, dynamic>?,
                  completions: (d['completions'] as List?) ?? const [],
                  map: ref.watch(_quranMapProvider(widget.studentId)).value,
                ),
                const SizedBox(height: 14),
                _stats(d),
                ..._assignments(d),
                const SizedBox(height: 20),
                const SectionHeading(kicker: 'السجل', title: 'آخر الأعمال'),
                const SizedBox(height: 10),
                ..._worksList(),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _header() => CardBox(
        child: Row(children: [
          Initials(widget.name ?? '', size: 52, gold: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.name ?? '', style: Theme.of(context).textTheme.titleMedium),
              if (widget.subtitle != null) Text(widget.subtitle!, style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
        ]),
      );

  Widget _stats(Map<String, dynamic> d) {
    final week = d['last_7_days'] as Map<String, dynamic>? ?? const {};
    final last = parseDate(d['last_review_date']);
    Widget cell(String label, String value) => Expanded(
          child: CardBox(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Column(children: [
              Text(value, style: const TextStyle(color: Brand.navy, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
            ]),
          ),
        );
    return Row(children: [
      cell('حفظ آخر 7 أيام (صفحة)', formatPages(((week['new_quarters'] as num?) ?? 0) / 4)),
      const SizedBox(width: 8),
      cell('مراجعة آخر 7 أيام (صفحة)', formatPages(((week['review_quarters'] as num?) ?? 0) / 4)),
      const SizedBox(width: 8),
      cell('آخر مراجعة', last == null ? '—' : '${last.day}/${last.month}'),
    ]);
  }

  List<Widget> _assignments(Map<String, dynamic> d) {
    final open = (d['open_assignments'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    if (open.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      for (final a in open)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: CardBox(
            color: Brand.goldSoft,
            child: Row(children: [
              const Icon(Icons.assignment_outlined, color: Brand.goldText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'واجب مفتوح من ${arabicDay(parseDate(a['work_date'])!)} · ${formatPages(((a['quarters'] as num?) ?? 0) / 4)} صفحة',
                  style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500),
                ),
              ),
            ]),
          ),
        ),
    ];
  }

  List<Widget> _worksList() {
    final q = Quran.instance;
    final out = <Widget>[];
    String? lastDate;
    for (final w in _works) {
      final date = w['work_date'] as String;
      if (date != lastDate) {
        lastDate = date;
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
          child: Text(arabicDay(parseDate(date)!), style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        ));
      }
      final kind = w['kind'] as String;
      final range = kind == 'reading'
          ? 'من صفحة ${w['start_idx']} إلى ${w['end_idx']}'
          : q.formatRange((w['start_idx'] as num?)?.toInt(), (w['end_idx'] as num?)?.toInt());
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: CardBox(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: kind == 'review' ? Brand.navyLight : Brand.goldSoft,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(workKinds[kind] ?? kind,
                  style: TextStyle(
                      color: kind == 'review' ? Brand.navy : Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                [if (kind != 'reading') '${formatPages(((w['quarters'] as num?) ?? 0) / 4)} صفحة', ?range].join(' · '),
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ]),
        ),
      ));
    }
    if (_works.isEmpty && _done) out.add(const AsyncBody.empty('لا أعمال مرصودة بعد'));
    if (_worksError != null) {
      out.add(Center(
        child: TextButton(onPressed: _more, child: Text('${ApiError.from(_worksError!).message} — إعادة المحاولة')),
      ));
    } else if (_loadingMore) {
      out.add(const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())));
    }
    return out;
  }
}

/// خريطة المصحف (D161): من الخادم، والخطأ أو انعدام الاتصال يعرض الخريطة الأساسية وحدها
final _quranMapProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, id) async {
  try {
    return await ref.watch(apiProvider).studentQuranMap(id);
  } catch (_) {
    return null;
  }
});

/// خريطة الأجزاء الثلاثين كالويب (components/QuranMap.tsx): المؤكَّد كحلي، والمحفوظ قبل الالتحاق بإطار كحلي
/// (أو كالمؤكَّد بخيار الإعدادات)، والحالي ذهبي، ونسبة ما سُجّل من كل جزء بالآيات شريطاً تحته، والمتبقي كحلي فاتح.
class _JuzMap extends StatelessWidget {
  const _JuzMap({required this.progress, required this.completions, this.map});
  final Map<String, dynamic>? progress;
  final List<dynamic> completions;
  final Map<String, dynamic>? map;

  @override
  Widget build(BuildContext context) {
    final asConfirmed = map?['previous_style'] == 'confirmed';
    final byJuz = {for (final x in (map?['juz'] as List? ?? const []).cast<Map>()) (x['juz'] as num).toInt(): x};
    final previous = {for (final j in (map?['previous'] as List? ?? const [])) (j as num).toInt()};
    final percent = {
      for (final x in (map?['juz'] as List? ?? const []).cast<Map>()) (x['juz'] as num).toInt(): (x['percent'] as num).toInt(),
    };
    final done = {
      for (final c in completions)
        if (c is Map && c['juz'] is num) (c['juz'] as num).toInt(),
      if (asConfirmed) ...previous,
    };
    // الحالي: جزء الموضع التالي من الخادم (D161)، وإلا عدّاد التقدم
    final current = (map?['current'] as num?)?.toInt() ?? (progress?['current_juz'] as num?)?.toInt();
    final anyImported = !asConfirmed && byJuz.values.any((x) => ((x['imported'] as num?) ?? 0) > 0);
    Widget legend(Color c, String t, {bool outlined = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3), border: outlined ? Border.all(color: Brand.navy, width: 2) : null),
          ),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
        ]);
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('خريطة المصحف الشريف', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 4, children: [
          legend(Brand.navy, 'مؤكَّد'),
          if (previous.isNotEmpty && !asConfirmed) legend(Brand.navyLight, 'محفوظ سابقاً', outlined: true),
          legend(Brand.gold, 'قيد الحفظ'),
          legend(Brand.goldLight, 'مسجَّل في النظام'),
          if (anyImported) legend(Brand.navy, 'من السجل السابق'),
          legend(Brand.navyLight, 'متبقٍّ'),
        ]),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          children: [
            for (var j = 1; j <= 30; j++)
              Builder(builder: (_) {
                final isDone = done.contains(j);
                final isPrev = !isDone && previous.contains(j);
                final isCurrent = j == current && !isDone && !isPrev;
                final pct = percent[j] ?? 0;
                final x = byJuz[j];
                final recPct = asConfirmed ? pct : ((x?['recorded_percent'] as num?)?.toInt() ?? pct);
                final impPct = asConfirmed ? 0 : (pct - recPct).clamp(0, 100);
                return Container(
                  decoration: BoxDecoration(
                    color: isDone ? Brand.navy : (isCurrent ? Brand.gold : Brand.navyLight),
                    borderRadius: BorderRadius.circular(8),
                    border: isPrev ? Border.all(color: Brand.navy, width: 2) : null,
                  ),
                  child: Stack(children: [
                    Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('$j',
                            style: TextStyle(color: isDone ? Brand.goldLight : Brand.navy, fontWeight: isDone || isCurrent || isPrev ? FontWeight.w800 : FontWeight.w500)),
                        if (isPrev) const Text('سابقاً', style: TextStyle(color: Brand.navy, fontSize: 9, fontWeight: FontWeight.w700)),
                        if (!isDone && !isPrev && !isCurrent && pct > 0) Text('$pct%', style: const TextStyle(color: Brand.goldText, fontSize: 9, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    if (pct > 0 && !isDone && !isPrev)
                      Positioned(
                        left: 4,
                        right: 4,
                        bottom: 4,
                        // المسجَّل ذهبي، والمستورد كحلي بعده
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: SizedBox(
                            height: 3,
                            child: Row(children: [
                              Expanded(flex: recPct, child: Container(color: isCurrent ? Brand.navyDeep : Brand.gold)),
                              Expanded(flex: impPct, child: Container(color: Brand.navy)),
                              Expanded(flex: (100 - recPct - impPct).clamp(0, 100), child: Container(color: Brand.white)),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                );
              }),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'أتمّ ${done.length} ${done.length == 1 ? 'جزءاً' : 'أجزاء'}${previous.isNotEmpty && !asConfirmed ? ' · محفوظ سابقاً ${previous.length}' : ''}${current == null ? '' : ' · الحالي $current'}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Brand.inkMuted),
        ),
      ]),
    );
  }
}
