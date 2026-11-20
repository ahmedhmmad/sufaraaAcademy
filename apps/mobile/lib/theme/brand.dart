import 'package:flutter/painting.dart';

/// ألوان الهوية البصرية لأكاديمية سفراء القرآن (CLAUDE.md).
/// تطابق `apps/web/lib/brand.ts` حرفاً بحرف، وألوان الحالات تطابق `apps/web/tailwind.config.cjs`؛
/// واختبار `test/brand_test.dart` يفشل إن اختلفت. لا قيم hex في الشاشات: استعمل [Brand] و [StatusColors] فقط.
abstract final class Brand {
  /// الكحلي الأساسي: العناوين والنصوص البارزة والحدود والأزرار الثانوية
  static const navy = Color(0xFF0F2352);

  /// الكحلي العميق: الترويسة والخلفيات الداكنة
  static const navyDeep = Color(0xFF0A1838);

  /// الكحلي الفاتح: الصفوف المتناوبة والتلميحات
  static const navyLight = Color(0xFFEEF2FB);

  /// الذهبي الأساسي: الإبرازات والحدود المميزة
  static const gold = Color(0xFFC9972B);

  /// طرفا التدرج الذهبي (#E6C373 ← #C9972B ← #A87A1D)
  static const goldLight = Color(0xFFE6C373);
  static const goldDark = Color(0xFFA87A1D);

  /// ذهبي داكن للنص على الأبيض: تسميات الحقول
  static const goldText = Color(0xFF845C17);

  /// ذهبي ناعم للخلفيات الفاتحة
  static const goldSoft = Color(0xFFF7EFD9);

  /// النص الأساسي والثانوي
  static const ink = Color(0xFF16203A);
  static const inkMuted = Color(0xFF5B6478);

  /// الحدود الخفيفة والورق الدافئ
  static const line = Color(0xFFE6E2D6);
  static const paper = Color(0xFFFBFAF6);
  static const white = Color(0xFFFFFFFF);

  /// التدرج الذهبي: زر الإجراء الرئيسي والشارات الاحتفالية فقط
  static const goldGradient = LinearGradient(
    begin: AlignmentDirectional.centerEnd,
    end: AlignmentDirectional.centerStart,
    colors: [goldLight, gold, goldDark],
    stops: [0, 0.55, 1],
  );
}

/// لون حالة: نص وخلفية وحد. لمعنى الحالة فقط (حضور، نجاح، خطأ)، لا للتزيين.
class StatusColor {
  const StatusColor(this.fg, this.bg, this.bd);
  final Color fg;
  final Color bg;
  final Color bd;
}

abstract final class StatusColors {
  /// حاضر، محفوظ، نجاح
  static const ok = StatusColor(Color(0xFF047857), Color(0xFFECFDF5), Color(0xFFA7F3D0));

  /// متأخر، تنبيه
  static const warn = StatusColor(Color(0xFFB45309), Color(0xFFFFFBEB), Color(0xFFFDE68A));

  /// غائب، خطأ
  static const bad = StatusColor(Color(0xFFB91C1C), Color(0xFFFEF2F2), Color(0xFFFECACA));

  /// معذور، معلومة
  static const info = StatusColor(Color(0xFF1D4ED8), Color(0xFFEFF6FF), Color(0xFFBFDBFE));
}
