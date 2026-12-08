// فصل التقدم بين البرامج (spec/106): العمل يُنسب لبرنامجه، وما لا برنامج له يُعدّ تحفيظاً.
// الاقتراح والسجل والتداخل يُقارن فيها عمل الطالب ببرنامجه الحالي فقط.

/** هل برنامج العمل هو برنامج الطالب الحالي؟ null في أي طرف = 'hifz'. */
export function samePrograms(workProgram: string | null | undefined, current: string | null | undefined): boolean {
  return (workProgram ?? 'hifz') === (current ?? 'hifz');
}

/** أعمال برنامج الطالب الحالي فقط. */
export function ofProgram<T extends { program?: string | null }>(items: T[], current: string | null | undefined): T[] {
  return items.filter((w) => samePrograms(w.program, current));
}
