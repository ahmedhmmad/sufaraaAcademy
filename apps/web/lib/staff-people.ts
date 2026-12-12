// صف واحد للشخص في قوائم الطاقم والتقارير مهما تعدّدت مراكزه ومسمّياته (D272، يلغي «صف لكل منصب ومركز» في D269).
// المراكز تُدمج في خانة واحدة مفصولة بفاصلة، والأدوار تظهر كلها بترتيب الأولوية.

/** ترتيب الأدوار من الأعلى إلى الأدنى (يطابق ترتيب تقرير الاستخدام) */
const ROLE_RANK = ['admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant', 'center_supervisor', 'teacher', 'staff'];
const rank = (r: string) => {
  const i = ROLE_RANK.indexOf(r);
  return i === -1 ? ROLE_RANK.length : i;
};

export interface CenterRef {
  id: string;
  name: string;
}
export interface Person<T> {
  user_id: string;
  /** عضويات الشخص المطابقة للتصفية بترتيب ورودها */
  items: T[];
  /** أدواره بلا تكرار، الأعلى أولاً */
  roles: string[];
  /** مراكزه بلا تكرار، مرتبة بالاسم */
  centers: CenterRef[];
}

/** يجمع العضويات في شخص واحد؛ يحفظ ترتيب أول ظهور لكل شخص */
export function groupByPerson<T extends { user_id: string; role: string }>(items: T[], centerOf: (item: T) => CenterRef | null): Person<T>[] {
  const out = new Map<string, Person<T>>();
  for (const it of items) {
    const p = out.get(it.user_id) ?? { user_id: it.user_id, items: [], roles: [], centers: [] };
    p.items.push(it);
    if (!p.roles.includes(it.role)) p.roles.push(it.role);
    const c = centerOf(it);
    if (c && !p.centers.some((x) => x.id === c.id)) p.centers.push(c);
    out.set(it.user_id, p);
  }
  for (const p of out.values()) {
    p.roles.sort((a, b) => rank(a) - rank(b));
    p.centers.sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  }
  return [...out.values()];
}

/** عدد الأشخاص المميّزين (لا العضويات) */
export const distinctPeople = (items: { user_id: string }[]): number => new Set(items.map((i) => i.user_id)).size;

/** أسماء المراكز مدمجة بفاصلة عربية، أو شرطة إن لم يكن له مركز */
export const joinCenters = (names: string[]): string => {
  const uniq = [...new Set(names.filter(Boolean))].sort((a, b) => a.localeCompare(b, 'ar'));
  return uniq.length ? uniq.join('، ') : '';
};
