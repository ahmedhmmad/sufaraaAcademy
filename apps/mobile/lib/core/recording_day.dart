import '../data/outbox_op.dart';

/// الجلسة الواحدة لا تنقسم على يومين: من منتصف الليل حتى 4:00 فجراً يتبع الرصد يوم أمس ما لم يكتمل.
/// يقابله في الموقع apps/web/lib/recording-day.ts.
const dayCutoffHour = 4;

/// يوم الرصد الجاري: تاريخ اليوم، وقبل 4:00 فجراً تاريخ أمس.
String recordingDay(DateTime now) => ymd(DateTime(now.year, now.month, now.hour < dayCutoffHour ? now.day - 1 : now.day));

/// يوم الجلسة المعروض. خارج الـNotifier لأن Riverpod ينشئه من جديد عند كل إعادة بناء.
class DaySession {
  String? shown;

  /// يوم الرصد حين ثُبّت [shown]؛ إذا تغيّر بدأ يوم جديد
  String? current;

  /// الشاشات المفتوحة: هل فيها ما لم يُحفظ؟ ما كُتب ليوم لا يُنقل إلى غيره.
  final guards = <bool Function()>{};
  bool get unsaved => guards.any((g) => g());
}
