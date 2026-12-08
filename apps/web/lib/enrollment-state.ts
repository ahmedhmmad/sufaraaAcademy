// D243/D244: أجزاء حالة التسجيل التي لا تعتمد على React. موضعها خارج components/EnrollmentState.tsx (ملف 'use client')
// لأن صفحات الخادم لا تستطيع استدعاء دالة مُصدَّرة من ملف عميل (تفشل الصفحة بـ«Attempted to call … from the server»).

export type EnrollmentStateValue = 'regular' | 'paused' | 'lapsed';
export type EnrollmentStateInfo = {
  attendance_state?: string | null;
  pause_reason?: string | null;
  expected_return?: string | null;
  state_since?: string | null;
};

export const ENROLLMENT_STATE_LABEL: Record<string, string> = {
  regular: 'مسجّل',
  'paused/temporary': 'متوقف (إجازة)',
  'paused/intermittent': 'متوقف (متقطّع)',
  lapsed: 'منقطع',
};

export function enrollmentStateKey(s: EnrollmentStateInfo): string {
  const st = s.attendance_state ?? 'regular';
  return st === 'paused' ? `paused/${s.pause_reason ?? 'intermittent'}` : st;
}

/** D244 بتعديل المالك 2026-12-08: كل متوقف (إجازةً أو متقطّعاً) والمنقطع لا يُسجَّل لهم حضور ولا غياب ولا رصد (والقاعدة تتخطاهم) */
export function attendanceBlocked(s: EnrollmentStateInfo): boolean {
  const st = s.attendance_state ?? 'regular';
  return st === 'lapsed' || st === 'paused';
}
