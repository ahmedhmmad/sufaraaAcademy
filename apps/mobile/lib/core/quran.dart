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
  Quran._(this.surahs, this.totalAyahs, this._bounds);

  final List<Surah> surahs;
  final int totalAyahs;
  final List<double> _bounds;

  static Quran? _instance;
  static Quran get instance => _instance!;

  static Future<void> load() async {
    _instance = parse(await rootBundle.loadString('assets/quran-surahs.json'));
  }

  static Quran parse(String json) {
    final rows = (jsonDecode(json) as List).cast<List>();
    var acc = 1;
    final surahs = <Surah>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      surahs.add(Surah(i + 1, r[0] as String, r[1] as int, acc, r[2] as int, r[3] as int));
      acc += r[1] as int;
    }
    // حدود السور على محور الصفحات المتصل (0..604)
    final bounds = <double>[
      for (var i = 0; i < surahs.length; i++)
        i > 0 && surahs[i - 1].endPage == surahs[i].startPage ? surahs[i].startPage - 0.5 : surahs[i].startPage - 1.0,
      604,
    ];
    return Quran._(surahs, acc - 1, bounds);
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

  /// مقدار النطاق بالأرباع تقديراً (كما suggestQuarters في الويب).
  int? suggestQuarters(int start, int end) {
    final a = positionOf(start);
    final b = positionOf(end);
    if (a == null || b == null || end < start) return null;
    double at(Surah s, int ayah) =>
        _bounds[s.number - 1] + (ayah / s.count) * (_bounds[s.number] - _bounds[s.number - 1]);
    final q = _jsRound((at(b.surah, b.ayah) - at(a.surah, a.ayah - 1)) * 4);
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

  /// الآية التالية في اتجاه الطالب (D161): داخل الجزء التالية دائماً، وبعد آخر الجزء أول الجزء التالي في اتجاهه
  /// (asc من الفاتحة ← الأعلى، desc من الجزء 30 ← الأدنى؛ فبعد الناس 6 تأتي الملك 1)
  int? nextAyahIdx(int end, String? direction) {
    if (end < 1 || end > totalAyahs) return null;
    final j = juzOf(end);
    if (end < juzEnd(j)) return end + 1;
    final next = direction == 'desc' ? (j == 1 ? 30 : j - 1) : (j == 30 ? 1 : j + 1);
    return juzStart[next - 1];
  }

  /// موضع البداية: بعد آخر آية في اتجاه الطالب، أو أول جزء البداية بلا سجل
  QuranPos? startAfter(int? lastEnd, String? direction, int? startJuz) {
    final idx = lastEnd != null ? nextAyahIdx(lastEnd, direction) : (startJuz != null && startJuz >= 1 && startJuz <= 30 ? juzStart[startJuz - 1] : null);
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
