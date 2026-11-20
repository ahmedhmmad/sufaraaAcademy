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
                _JuzMap(progress: d['progress'] as Map<String, dynamic>?, completions: (d['completions'] as List?) ?? const []),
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

/// خريطة الأجزاء الثلاثين: المكتمل ذهبي، والحالي بحد ذهبي، والباقي كحلي فاتح.
class _JuzMap extends StatelessWidget {
  const _JuzMap({required this.progress, required this.completions});
  final Map<String, dynamic>? progress;
  final List<dynamic> completions;

  @override
  Widget build(BuildContext context) {
    final done = {
      for (final c in completions)
        if (c is Map && c['juz'] is num) (c['juz'] as num).toInt(),
    };
    final current = (progress?['current_juz'] as num?)?.toInt();
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('خريطة الأجزاء', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          children: [
            for (var j = 1; j <= 30; j++)
              Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: done.contains(j) ? Brand.gold : (j == current ? Brand.goldSoft : Brand.navyLight),
                  borderRadius: BorderRadius.circular(8),
                  border: j == current ? Border.all(color: Brand.gold, width: 2) : null,
                ),
                child: Text('$j',
                    style: TextStyle(
                      color: done.contains(j) ? Brand.white : Brand.navy,
                      fontWeight: j == current || done.contains(j) ? FontWeight.w700 : FontWeight.w500,
                    )),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text('أتمّ ${done.length} ${done.length == 1 ? 'جزءاً' : 'أجزاء'}${current == null ? '' : ' · الحالي $current'}',
            textAlign: TextAlign.center, style: const TextStyle(color: Brand.inkMuted)),
      ]),
    );
  }
}
