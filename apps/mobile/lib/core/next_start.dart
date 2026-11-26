// بداية الحفظ المقترحة من نطاق مكتوب في ملاحظات آخر تقرير شهري (D106)، كما في الويب:
// apps/web/lib/reports/next-start.ts (nextStartFromNotes) وجزء النطاق من notes-range.ts (parseNotesRange).
// نُقل ما يلزم للاقتراح فقط: نهاية النطاق واتجاهه وأخطاؤه. الحالات نفسها في test/next_start_test.dart.
import 'quran.dart';

class ReportStart {
  const ReportStart({required this.surah, required this.ayah, required this.descending, required this.after});
  final int surah;
  final int ayah;
  final bool descending;

  /// ما بُني عليه الاقتراح، مثل «إلى الأحقاف 5»
  final String after;
}

/// توحيد الإملاء للمطابقة: بلا تشكيل ولا «سورة»، والهمزات والياء والتاء المربوطة
String _norm(String s) => s
    .replaceAll(RegExp('[ً-ٰٟـ]'), '')
    .replaceFirst(RegExp(r'^سورة\s+'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _doneRe = RegExp(r'\s*(تمت|تم|كاملة|كامله|كاملا|كاملاً)$');

class _End {
  const _End(this.surah, this.ayah, this.issue);
  final Surah? surah;
  final int? ayah;
  final bool issue;
}

Map<String, Surah>? _byNameCache;
Map<String, Surah> _byName(Quran q) {
  final m = _byNameCache ??= {for (final s in q.surahs) _norm(s.name): s};
  for (final pair in const [['الانشقاق', 'الإنشقاق'], ['الاحقاف', 'الأحقاف']]) {
    final s = m[_norm(pair[1])];
    if (s != null) m[_norm(pair[0])] = s;
  }
  return m;
}

_End _end(Quran q, String text, {bool ayahOptional = false}) {
  final raw = text.trim().replaceAllMapped(RegExp(r'\(\s*(\d{1,3})\s*\)'), (m) => ' ${m[1]}').trim();
  final done = _doneRe.hasMatch(raw);
  final m = RegExp(r'^(.*?)\s*(\d{1,3})?$').firstMatch(raw.replaceFirst(_doneRe, ''));
  var name = (m?[1] ?? '').trim().replaceFirst(RegExp(r'[\s\-–،,:]*(?:الآية|آية)?[\s\-–،,:]*$'), '').trim();
  final words = name.split(RegExp(r'\s+'));
  if (words.length == 2 && _norm(words[0]) == _norm(words[1])) name = words[0];
  final s = _byName(q)[_norm(name)];
  final ayah = m?[2] != null ? int.parse(m![2]!) : (done && s != null ? s.count : null);
  if (s == null) return _End(null, ayah, true);
  if (ayah == null) return _End(s, null, !ayahOptional);
  if (ayah < 1 || ayah > s.count) return _End(s, ayah, true);
  return _End(s, ayah, false);
}

/// الآية التالية بعد (سورة، آية): الأمامي التالية وبعد آخر السورة أول التالية، والعكسي أول السورة السابقة؛ null إن لم يبقَ شيء
({int surah, int ayah})? nextAfter(Quran q, int surah, int ayah, bool descending) {
  if (surah < 1 || surah > q.surahs.length) return null;
  final s = q.surahs[surah - 1];
  if (ayah < 1 || ayah > s.count) return null;
  if (ayah < s.count) return (surah: surah, ayah: ayah + 1);
  final next = descending ? surah - 1 : surah + 1;
  return next >= 1 && next <= q.surahs.length ? (surah: next, ayah: 1) : null;
}

/// الاقتراح من ملاحظة تقرير سابق فيها النطاق («من الفتح 24 إلى الأحقاف 5»)، أو null إن لم يُعرف موضع الانتهاء بدقة
ReportStart? nextStartFromNotes(Quran q, String? notes) {
  final text = (notes ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return null;
  Surah? toSurah;
  int? toAyah;
  var descending = false;
  var issues = false;
  for (final raw in text.split('·')) {
    final seg = raw.trim();
    if (seg.isEmpty) continue;
    RegExpMatch? m;
    if ((m = RegExp(r'^آخر ما وصل إليه\s*:\s*(.+)$').firstMatch(seg)) != null) {
      final v = m![1]!.trim();
      final done = RegExp(r'\s*(تمت|تم|كاملة|كامله)$').hasMatch(v);
      final r = _end(q, v.replaceFirst(RegExp(r'\s*(تمت|تم|كاملة|كامله)$'), ''), ayahOptional: true);
      if (r.surah != null) {
        toSurah = r.surah;
        toAyah = done ? r.surah!.count : r.ayah;
        if (!done && r.issue) issues = true;
        continue;
      }
    }
    if ((m = RegExp(r'^الموضع\s*:\s*من\s+(.+?)\s*[-–]\s*(.+)$').firstMatch(seg)) != null) {
      final a = _end(q, m![1]!, ayahOptional: true);
      final b = _end(q, m[2]!, ayahOptional: true);
      toSurah = b.surah;
      toAyah = b.ayah;
      descending = a.surah != null && b.surah != null && a.surah!.number > b.surah!.number;
      if (a.issue || b.issue) issues = true;
      continue;
    }
    if ((m = RegExp(r'^من\s+(.+?)\s+إلى\s+(.+)$').firstMatch(seg)) != null) {
      final l = m![1]!.trim();
      final r = m[2]!.replaceFirst('(كتاب القراءة)', '').trim();
      if (RegExp(r'^\*+$').hasMatch(l) && RegExp(r'^\*+$').hasMatch(r)) continue;
      if (RegExp(r'^صفحة\s*\d+$').hasMatch(l) && RegExp(r'^صفحة\s*\d+$').hasMatch(r)) continue;
      final a = _end(q, l);
      final b = _end(q, r);
      toSurah = b.surah;
      toAyah = b.ayah;
      descending = a.surah != null && b.surah != null && a.surah!.number > b.surah!.number;
      if (a.issue || b.issue) issues = true;
    }
  }
  if (toSurah == null || toAyah == null || issues) return null;
  final n = nextAfter(q, toSurah.number, toAyah, descending);
  return n == null ? null : ReportStart(surah: n.surah, ayah: n.ayah, descending: descending, after: 'إلى ${toSurah.name} $toAyah');
}

/// أحدث تقرير أولاً: أول ملاحظة يُستخرج منها اقتراح
ReportStart? latestReportStart(Quran q, Iterable<String?> notesNewestFirst) {
  for (final n in notesNewestFirst) {
    final s = nextStartFromNotes(q, n);
    if (s != null) return s;
  }
  return null;
}
