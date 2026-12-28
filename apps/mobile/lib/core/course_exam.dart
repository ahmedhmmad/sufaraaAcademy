import '../features/reports/program_exam.dart' show parseMark;

// اختبار الدورة (spec/119، spec/120، D296): نقل لـ course-exam-items.ts وcourse-committee.ts في الويب.

const courseExamKinds = {'course_final': 'نهائي دورة', 'course_test': 'اختبار دورة'};

const courseExamStatus = {
  'pending_approval': 'بانتظار اعتماد المشرف',
  'draft': 'مسودة',
  'scheduled': 'جاهز للرصد',
  'scoring': 'قيد الرصد',
  'scored': 'أُرسل إلى مشرف المركز',
  'pending_department': 'بانتظار مدير الدورات',
  'approved': 'معتمد',
  'reopened': 'أُعيد إليك للتعديل',
  'cancelled': 'ملغى',
};

typedef ExamItemDraft = ({String label, String max});

const maxExamItems = 10;
const suggestedExamItems = <ExamItemDraft>[
  (label: 'الاختبار النظري', max: '30'),
  (label: 'الاختبار العملي', max: '60'),
  (label: 'الالتزام', max: '10'),
];

String _clean(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');
double _round2(num n) => (n * 100).round() / 100;

/// رقم بلا كسر زائد: 30 لا 30.0
String examNumber(num n) => n == n.roundToDouble() ? '${n.toInt()}' : '$n';

double examItemsTotal(List<ExamItemDraft> items) => _round2(items.fold<double>(0, (s, i) => s + (parseMark(i.max) ?? 0)));

/// أول خطأ في التقسيم، أو null إن صلح
String? examItemsError(List<ExamItemDraft> items) {
  if (items.isEmpty) return 'أضف بنداً واحداً على الأقل';
  if (items.any((i) => _clean(i.label).isEmpty)) return 'اكتب اسم كل بند';
  if (items.map((i) => _clean(i.label)).toSet().length != items.length) return 'لا يتكرر اسم البند';
  for (final i in items) {
    final n = parseMark(i.max);
    if (n == null || n <= 0 || _round2(n) != n) return 'الدرجة العظمى لبند «${_clean(i.label)}» رقم أكبر من 0';
  }
  final t = examItemsTotal(items);
  return t == 100 ? null : 'مجموع البنود ${examNumber(t)}، ويجب أن يكون 100';
}

/// ما يُرسل إلى الخادم: null = درجة واحدة من 100
List<Map<String, dynamic>>? examItemsPayload(bool split, List<ExamItemDraft> items) =>
    split ? [for (final i in items) {'label': _clean(i.label), 'max': parseMark(i.max)}] : null;

/// بنود اختبار قائم للتعديل؛ والاختبار من 100 (بند واحد) يعود بلا تقسيم
({bool split, List<ExamItemDraft> items}) examItemsOf(Map? criteria) {
  final items = ((criteria?['items'] as List?) ?? const []).cast<Map>();
  if (items.length <= 1) return (split: false, items: suggestedExamItems);
  return (split: true, items: [for (final i in items) (label: '${i['label']}', max: examNumber(i['max'] as num))]);
}

const committeeGroups = {1: 'معلم الدورة', 2: 'من المركز', 3: 'من مراكز أخرى'};

/// الأسماء الخارجية: اسم في كل سطر، بلا فراغات زائدة ولا تكرار
List<String> parseExternal(String text) => text.split(RegExp(r'\r?\n')).map(_clean).where((s) => s.isNotEmpty).toSet().toList();

/// البحث بالاسم أو المركز؛ والمختارون ظاهرون دائماً
List<Map<String, dynamic>> filterStaff(List<Map<String, dynamic>> staff, String q, Set<String> picked) {
  final n = q.trim();
  if (n.isEmpty) return staff;
  return staff.where((s) => picked.contains(s['user_id']) || '${s['name']}'.contains(n) || '${s['centers'] ?? ''}'.contains(n)).toList();
}

/// المبدئي: المنشئ إن كان معلم الدورة، وإلا معلموها
Set<String> defaultCommittee(List<Map<String, dynamic>> staff, String? myId) {
  final own = {for (final s in staff) if (s['group'] == 1) s['user_id'] as String};
  return myId != null && own.contains(myId) ? {myId} : own;
}
