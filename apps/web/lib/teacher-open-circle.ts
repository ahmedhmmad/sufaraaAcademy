// D186 (spec/79): بيانات نموذج «افتتاح حلقة تحفيظ» للمعلم ← معاملات teacher_open_circle، مع التحقق قبل الإرسال.
// مشترك بين صفحة الويب واختباراتها؛ والتطبيق يطبّق القواعد نفسها (open_circle_screen.dart).

export interface OpenCircleCenter {
  id: string;
  name: string;
  programs: { id: string; name: string; gender: string | null; capacity: number | null; delivery_mode: string | null }[];
}

export interface OpenCircleInput {
  center: string;
  program: string; // برنامج الكتالوج، فارغ = بلا برنامج
  name: string;
  gender: string;
  level: string;
  capacity: string;
  programs: string[]; // برامج التحفيظ داخل الحلقة (D104/D128)
  weekdays: number[]; // 1..7
  delivery_mode: string;
  location: string;
  meeting_link: string;
}

export type OpenCircleArgs = {
  p_center: string;
  p_name: string;
  p_program: string | null;
  p_gender: string;
  p_level: string | null;
  p_capacity: number | null;
  p_programs: string[];
  p_weekdays: number[];
  p_delivery_mode: string;
  p_location: string | null;
  p_meeting_link: string | null;
  p_client_op_id: string;
};

/** يعيد المعاملات، أو قائمة الحقول الناقصة أو الخاطئة (بأسمائها العربية للعرض). */
export function openCircleArgs(f: OpenCircleInput, opId: string): { ok: true; args: OpenCircleArgs } | { ok: false; fields: string[] } {
  const bad: string[] = [];
  const name = f.name.trim();
  const cap = f.capacity.trim();
  const capacity = cap ? Number(cap) : null;
  if (!f.center) bad.push('المركز');
  if (name.length < 2) bad.push('اسم الحلقة');
  if (!['m', 'f', 'mixed'].includes(f.gender)) bad.push('الجنس');
  if (capacity !== null && !(Number.isInteger(capacity) && capacity >= 1 && capacity <= 500)) bad.push('السعة');
  if (!f.programs.length) bad.push('برامج الحلقة');
  if (f.weekdays.some((d) => !Number.isInteger(d) || d < 1 || d > 7)) bad.push('أيام الحلقة');
  if (!['in_person', 'online', 'hybrid'].includes(f.delivery_mode)) bad.push('طريقة الانعقاد');
  const link = f.meeting_link.trim();
  if (link && !/^https?:\/\/\S+$/i.test(link)) bad.push('رابط اللقاء');
  if (bad.length) return { ok: false, fields: bad };
  return {
    ok: true,
    args: {
      p_center: f.center,
      p_name: name,
      p_program: f.program || null,
      p_gender: f.gender,
      p_level: f.level.trim() || null,
      p_capacity: capacity,
      p_programs: [...new Set(f.programs)],
      p_weekdays: [...new Set(f.weekdays)].sort((a, b) => a - b),
      p_delivery_mode: f.delivery_mode,
      p_location: f.location.trim() || null,
      p_meeting_link: link || null,
      p_client_op_id: opId,
    },
  };
}
