import 'quran.dart';

// تداخل نطاق جديد مع عمل سابق من النوع نفسه (حفظ أو مراجعة أو تثبيت): يُنبَّه المعلم ويؤكد قبل الحفظ.
// مطابق لـ apps/web/lib/work-overlap.ts.

typedef PastRange = ({String kind, int? start, int? end, String date});

/// الآيات التي يغطيها نطاق بالفهرس العام؛ والعابر إلى سورة قبله (D161) باقي سورة البداية والسور بينهما وأول سورة النهاية.
List<(int, int)> rangeSpans(Quran q, int start, int end) {
  if (end >= start) return [(start, end)];
  final a = q.positionOf(start);
  final b = q.positionOf(end);
  if (a == null || b == null) return const [];
  final spans = [(start, a.surah.first + a.surah.count - 1), (b.surah.first, end)];
  final midFrom = b.surah.first + b.surah.count;
  final midTo = a.surah.first - 1;
  if (midFrom <= midTo) spans.add((midFrom, midTo));
  return spans;
}

bool rangesOverlap(Quran q, int s1, int e1, int s2, int e2) {
  final b = rangeSpans(q, s2, e2);
  return rangeSpans(q, s1, e1).any((x) => b.any((y) => x.$1 <= y.$2 && y.$1 <= x.$2));
}

/// أحدث عمل سابق من النوع نفسه يتداخل نطاقه مع النطاق الجديد ([past] الأحدث أولاً).
PastRange? findOverlap(Quran q, String kind, int start, int end, Iterable<PastRange> past) {
  for (final p in past) {
    if (p.kind != kind || p.start == null || p.end == null) continue;
    if (kind == 'reading') {
      if (start <= p.end! && p.start! <= end) return p;
    } else if (rangesOverlap(q, start, end, p.start!, p.end!)) {
      return p;
    }
  }
  return null;
}

String overlapWarning(Quran q, String label, int start, int end, PastRange hit) {
  if (hit.kind == 'reading') {
    final first = start > hit.start! ? start : hit.start!;
    final last = end < hit.end! ? end : hit.end!;
    final pages = first == last ? 'الصفحة $first' : 'الصفحات من $first إلى $last';
    return '$label: سبق تسجيل $pages يوم ${hit.date}. هل تريد حفظ القراءة مع ذلك؟';
  }
  return '$label: ${q.formatRange(start, end)} يتداخل مع ما سُجّل له يوم ${hit.date} (${q.formatRange(hit.start, hit.end)}). هل تحفظه مع ذلك؟';
}
