/** تجميع الشهادات المنتظِرة: لكل اختبار (بمعرّفه) مجموعة، وما لا اختبار له بالمركز والعنوان */
export interface Groupable { id: string; exam_id: string | null; center: string; related: string | null }
export interface CertGroup<T extends Groupable> { key: string; title: string; items: T[] }

export function groupCertificates<T extends Groupable>(rows: T[]): CertGroup<T>[] {
  const map = new Map<string, CertGroup<T>>();
  for (const r of rows) {
    const key = r.exam_id ? `e:${r.exam_id}` : `c:${r.center}|${r.related ?? ''}`;
    const g = map.get(key) ?? { key, title: `${r.center} · ${r.related ?? 'شهادة'}`, items: [] };
    g.items.push(r);
    map.set(key, g);
  }
  return [...map.values()];
}
