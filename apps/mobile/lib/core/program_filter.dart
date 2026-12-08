// فصل التقدم بين البرامج (spec/106)، كـapps/web/lib/program-filter.ts: العمل يُنسب لبرنامجه، وما لا برنامج له يُعدّ تحفيظاً.
// البداية المقترحة وآخر ما سُجّل والتداخل تُقارن عمل الطالب ببرنامجه في الحلقة فقط.

/// هل برنامج العمل هو برنامج الطالب الحالي؟ null في أي طرف = 'hifz'.
bool samePrograms(String? workProgram, String? current) => (workProgram ?? 'hifz') == (current ?? 'hifz');

/// أعمال برنامج الطالب الحالي فقط.
List<T> ofProgram<T extends Map>(Iterable<T> items, String? current) =>
    items.where((w) => samePrograms(w['program'] as String?, current)).toList();
