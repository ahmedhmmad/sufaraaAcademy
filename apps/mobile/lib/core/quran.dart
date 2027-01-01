import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

// نقل لـ apps/web/lib/quran.ts (D53، والفجوة 50 §4-ح). المصدر `assets/quran-surahs.json` نسخة من
// apps/web/lib/quran-surahs.json، و test/quran_test.dart يقارنهما ويختبر نفس حالات الويب.

class Surah {
  const Surah(this.number, this.name, this.count, this.first, this.startPage, this.endPage);
  final int number;
  final String name;
  final int count;

  /// الفهرس العام لأول آية (1..6236)
  final int first;
  final int startPage;
  final int endPage;
}

class QuranPos {
  const QuranPos(this.surah, this.ayah);
  final Surah surah;
  final int ayah;
}

class Quran {
  Quran._(this.surahs, this.totalAyahs, this._pageOf, this._onPage);

  final List<Surah> surahs;
  final int totalAyahs;

  /// السور بترتيب قائمة الاختيار (D296): «تصاعدي» (desc) من الناس إلى الفاتحة، وغيره من الفاتحة إلى الناس.
  /// للعرض وحده؛ الوصول برقم السورة يبقى من [surahs].
  List<Surah> surahsFor(String? direction) => direction == 'desc' ? surahs.reversed.toList() : surahs;

  /// صفحة كل آية في مصحف المدينة من ref.quran_ayahs (D174)، وعدد آيات كل صفحة؛ فارغة إن لم يُحمَّل الملف
  final List<int> _pageOf;
  final List<int> _onPage;

  static Quran? _instance;
  static Quran get instance => _instance!;

  static Future<void> load() async {
    _instance = parse(await rootBundle.loadString('assets/quran-surahs.json'), pages: await rootBundle.loadString('assets/quran-pages.json'));
  }

  /// [pages]: assets/quran-pages.json (صفحة كل آية، نسخة من apps/web/lib/quran-pages.json)
  static Quran parse(String json, {String? pages}) {
    final rows = (jsonDecode(json) as List).cast<List>();
    var acc = 1;
    final surahs = <Surah>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      surahs.add(Surah(i + 1, r[0] as String, r[1] as int, acc, r[2] as int, r[3] as int));
      acc += r[1] as int;
    }
    final pageOf = pages == null ? <int>[] : (jsonDecode(pages) as List).cast<int>();
    final onPage = List<int>.filled(605, 0);
    for (final pg in pageOf) {
      onPage[pg]++;
    }
    return Quran._(surahs, acc - 1, pageOf, onPage);
  }

  int? index(int surah, int ayah) {
    if (surah < 1 || surah > surahs.length) return null;
    final s = surahs[surah - 1];
    if (ayah < 1 || ayah > s.count) return null;
    return s.first + ayah - 1;
  }

  QuranPos? positionOf(int idx) {
    if (idx < 1 || idx > totalAyahs) return null;
    var lo = 0;
    var hi = surahs.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (surahs[mid].first <= idx) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return QuranPos(surahs[lo], idx - surahs[lo].first + 1);
  }

  /// صفحات نطاق [from, to]: لكل صفحة حصة آيات النطاق منها (كحساب الإنجاز في الخادم، D174)
  double _pagesOf(int from, int to) {
    var pages = 0.0;
    for (var i = from; i <= to; i++) {
      pages += 1 / _onPage[_pageOf[i - 1]];
    }
    return pages;
  }

  /// مقدار النطاق بالأرباع من صفحة كل آية في مصحف المدينة (D185؛ كـ suggestQuarters في الويب)
  int? suggestQuarters(int start, int end) {
    final a = positionOf(start);
    final b = positionOf(end);
    if (a == null || b == null || _pageOf.length != totalAyahs) return null;
    final double pages;
    if (end >= start) {
      pages = _pagesOf(start, end);
    } else {
      // «تصاعدي» العابر إلى سورة قبله (D161): باقي البداية، والسور بينهما، وأول النهاية
      if (a.surah.number == b.surah.number) return null;
      pages = _pagesOf(start, a.surah.first + a.surah.count - 1) + _pagesOf(b.surah.first + b.surah.count, a.surah.first - 1) + _pagesOf(b.surah.first, end);
    }
    final q = _jsRound(pages * 4);
    return q < 1 ? 1 : q;
  }

  /// «الكهف 1–15» أو «الفاتحة 7 ← البقرة 5».
  String? formatRange(int? start, int? end) {
    if (start == null || end == null) return null;
    final a = positionOf(start);
    final b = positionOf(end);
    if (a == null || b == null) return null;
    if (a.surah.number == b.surah.number) {
      return a.ayah == b.ayah ? '${a.surah.name} ${a.ayah}' : '${a.surah.name} ${a.ayah}–${b.ayah}';
    }
    return '${a.surah.name} ${a.ayah} ← ${b.surah.name} ${b.ayah}';
  }

  /// الآية التالية لفهرس (لاستكمال الحفظ من حيث انتهى الطالب).
  QuranPos? nextPosition(int idx) => positionOf(idx + 1);

  /// بداية الأجزاء الثلاثين بالفهرس العام؛ مطابق لـ private.juz_start في الخادم ولـ JUZ_START في الويب (D161)
  static const juzStart = [1, 149, 260, 386, 517, 641, 751, 900, 1042, 1201, 1328, 1479, 1649, 1803, 2030, 2215, 2484, 2674, 2876, 3215, 3386, 3564, 3733, 4090, 4265, 4511, 4706, 5105, 5242, 5673];

  int juzEnd(int juz) => juz == 30 ? totalAyahs : juzStart[juz] - 1;

  int juzOf(int idx) {
    var j = 1;
    for (var k = 1; k <= 30; k++) {
      if (juzStart[k - 1] <= idx) j = k;
    }
    return j;
  }

  /// الآية التالية في اتجاه الطالب (D161، كالخادم والويب): الآيات داخل السورة بترتيبها، وبعد آخر السورة
  /// «تنازلي» (asc) أول التالية، و«تصاعدي» (desc) أول التي قبلها (النازعات 46 ← النبأ 1، والنبأ 40 ← المرسلات 1)
  int? nextAyahIdx(int end, String? direction) {
    final p = positionOf(end);
    if (p == null) return null;
    if (p.ayah < p.surah.count) return end + 1;
    if (direction == 'desc') return surahs[(p.surah.number == 1 ? 114 : p.surah.number - 1) - 1].first;
    return end == totalAyahs ? 1 : end + 1;
  }

  /// الختم (مطابق لـ khatmReached في الويب): الآية التالية تعود إلى بداية تسلسل الطالب وجزؤه الأخير مكتمل، فلا حفظ تالياً
  bool khatmReached(int? next, Map<String, dynamic>? progress) {
    final done = (progress?['quarters_in_current_juz'] as num?), limit = (progress?['juz_limit_quarters'] as num?);
    if (next == null || done == null || limit == null || done < limit) return false;
    final dir = progress!['direction'] as String?;
    return next == juzEntryIdx((progress['start_juz'] as num?)?.toInt() ?? (dir == 'desc' ? 30 : 1), dir);
  }

  /// أول الجزء بلا سجل: من الفاتحة أوله، ومن الناس أول آخر سورة فيه
  int juzEntryIdx(int juz, String? direction) {
    final start = juzStart[juz - 1];
    if (direction != 'desc') return start;
    final f = positionOf(juzEnd(juz))!.surah.first;
    return f > start ? f : start;
  }

  /// موضع البداية: بعد آخر آية في اتجاه الطالب، أو أول جزء البداية بلا سجل
  QuranPos? startAfter(int? lastEnd, String? direction, int? startJuz) {
    final idx = lastEnd != null ? nextAyahIdx(lastEnd, direction) : (startJuz != null && startJuz >= 1 && startJuz <= 30 ? juzEntryIdx(startJuz, direction) : null);
    return idx == null ? null : positionOf(idx);
  }
}

/// Math.round في JavaScript: النصف يُقرَّب للأعلى دائماً (Dart يقرّب -0.5 بعيداً عن الصفر).
int _jsRound(double x) => (x + 0.5).floor();

/// الصفحات للعرض: 1، 0.5، 1.25 (بلا أصفار زائدة).
String formatPages(num pages) {
  final s = pages.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}
