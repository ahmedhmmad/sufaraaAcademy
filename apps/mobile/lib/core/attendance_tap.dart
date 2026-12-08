/// حضور الطالب في شاشة الحلقة: ضغطة على حالته الحالية مرة ثانية تلغي حضور ذلك اليوم (طلب المالك 2026-12-08).
/// علامة «امسح حضور اليوم» في التعديلات غير المحفوظة.
const clearAttendance = 'clear';

/// الحالة المعروضة: المعدَّلة هنا، أو المسجَّلة؛ و«الإلغاء» لا حالة.
String? shownAttendance({String? recorded, String? pending}) => pending == clearAttendance ? null : pending ?? recorded;

/// التعديل غير المحفوظ بعد ضغطة [tapped]، وnull = لا تعديل (يبقى المسجَّل كما هو).
/// - الضغط على الحالة المعروضة نفسها: يُلغى حضور اليوم (يُمسح المسجَّل، أو يُتراجع عن اختيار لم يُحفظ).
/// - غيرها: تُختار، وإن كانت هي المسجَّلة فلا تعديل.
String? attendanceAfterTap({String? recorded, String? pending, required String tapped}) {
  if (tapped == shownAttendance(recorded: recorded, pending: pending)) {
    return recorded == null ? null : clearAttendance;
  }
  return tapped == recorded ? null : tapped;
}
