/**
 * اسم الحلقة أو الدورة كما يُعرض في الشاشات: «الاسم الرئيسي - الاسم الفرعي» (بطلب المالك 2026-11-30).
 * الاسم الفرعي (circles.group_note، D114) يميّز دورتين بالاسم نفسه، مثل «دورة القراءة العربية - الثامن أ».
 */
export function circleLabel(name: string, note?: string | null): string {
  const sub = note?.trim();
  return sub ? `${name} - ${sub}` : name;
}

/** اسم الحلقة المعروض من صف مضمَّن من Supabase (`circles(name, group_note)`)، أو «—» إن لم يُقرأ */
export function circleName(row: unknown): string {
  const c = row as { name?: string; group_note?: string | null } | null;
  return c?.name ? circleLabel(c.name, c.group_note) : '—';
}
