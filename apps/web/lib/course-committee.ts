/** لجنة اختبار الدورة (spec/119): أصحاب حسابات من أي مركز، وأسماء من خارج الأكاديمية */
export interface CommitteeStaff {
  user_id: string;
  name: string;
  centers: string | null;
  /** 1 معلم الدورة، 2 من المركز، 3 من مركز آخر */
  group: 1 | 2 | 3;
}

export const COMMITTEE_GROUPS: Record<CommitteeStaff['group'], string> = { 1: 'معلم الدورة', 2: 'من المركز', 3: 'من مراكز أخرى' };

/** الأسماء الخارجية: اسم في كل سطر، بلا فراغات زائدة ولا تكرار */
export function parseExternal(text: string): string[] {
  return [...new Set(text.split(/\r?\n/).map((s) => s.trim().replace(/\s+/g, ' ')).filter(Boolean))];
}

/** البحث بالاسم أو المركز؛ والمختارون ظاهرون دائماً */
export function filterStaff(staff: CommitteeStaff[], q: string, picked: string[]): CommitteeStaff[] {
  const n = q.trim();
  return n ? staff.filter((s) => picked.includes(s.user_id) || s.name.includes(n) || (s.centers ?? '').includes(n)) : staff;
}

/** المبدئي: المنشئ إن كان معلم الدورة، وإلا معلموها */
export function defaultCommittee(staff: CommitteeStaff[], myId?: string): string[] {
  const own = staff.filter((s) => s.group === 1).map((s) => s.user_id);
  return myId && own.includes(myId) ? [myId] : own;
}

export function approvalMessage(c?: { requested: number; skipped: number }, status?: string): string {
  if (status === 'pending_department') return 'اعتُمدت النتائج، وأُرسلت إلى مدير القسم';
  if (!c) return 'اعتُمدت النتائج';
  const base = c.requested ? `اعتُمدت النتائج، وأُرسل طلب ${c.requested} شهادة إلى الإدارة` : 'اعتُمدت النتائج';
  return c.skipped ? `${base}. تعذّر طلب ${c.skipped}؛ اطلبها من تبويب «شهادات الناجحين»` : base;
}
