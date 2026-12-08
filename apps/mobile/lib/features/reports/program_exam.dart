// اختبار البرنامج بلجنة (spec/107): منطق مطابق لـ apps/web/lib/program-exam.ts. المعتمد دائماً ما يحسبه الخادم.

const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';

/// درجة من 0 إلى 100 (تقبل الأرقام العربية)، أو null إن لم تصلح.
double? parseMark(String raw) {
  final s = raw.trim().split('').map((ch) {
    final i = _arabicDigits.indexOf(ch);
    return i < 0 ? ch : '$i';
  }).join();
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(s)) return null;
  final n = double.parse(s);
  return n >= 0 && n <= 100 ? n : null;
}

/// يطابق private.compute_exam_result: تقريب إلى خانتين، وأعلى حد أدنى لا يتجاوز الدرجة، والنجاح عند درجة النجاح فما فوق.
({double total, String grade, bool passed}) gradeFromBands(num mark, List<Map<String, dynamic>> bands, num passMark) {
  final total = (mark.clamp(0, 100) * 100).round() / 100;
  final sorted = bands.where((b) => (b['min'] as num) <= total).toList()
    ..sort((a, b) => (b['min'] as num).compareTo(a['min'] as num));
  return (total: total, grade: sorted.isEmpty ? '' : sorted.first['label'] as String, passed: total >= passMark);
}

typedef CandidateRow = ({String id, String program, String next});

/// المختبَرون المختارون بحقل البرنامج التالي لكل منهم، أو رسالة الخطأ.
({List<Map<String, String>>? candidates, String? error}) buildProgramExamCandidates(List<CandidateRow> rows, List<String> picked) {
  final chosen = rows.where((r) => picked.contains(r.id)).toList();
  if (chosen.isEmpty) return (candidates: null, error: 'اختر طالباً واحداً على الأقل');
  if (chosen.map((r) => r.program).toSet().length > 1) return (candidates: null, error: 'يشترط أن يكون المختبَرون كلهم في البرنامج نفسه');
  if (chosen.any((r) => r.next.isEmpty)) return (candidates: null, error: 'حدّد البرنامج التالي لكل طالب مختار');
  if (chosen.any((r) => r.next == r.program)) return (candidates: null, error: 'البرنامج التالي يختلف عن برنامج الطالب الحالي');
  return (candidates: [for (final r in chosen) {'student_id': r.id, 'next_program': r.next}], error: null);
}

/// ملخص الإرسال: الناجحون والراسبون ومن لم يُرصد.
({List<String> passed, List<String> failed, List<String> missing}) submissionSummary(
    List<({String name, Map<String, dynamic>? result})> rows) {
  return (
    passed: [for (final r in rows) if (r.result?['passed'] == true) r.name],
    failed: [for (final r in rows) if (r.result != null && r.result?['passed'] != true) r.name],
    missing: [for (final r in rows) if (r.result == null) r.name],
  );
}
