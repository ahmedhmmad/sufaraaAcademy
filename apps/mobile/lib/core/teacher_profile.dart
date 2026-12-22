import 'texts.dart';

// «بياناتي» (D277): نقل apps/web/lib/teacher-profile.ts و cv-file.ts بالرسائل نفسها؛ أي تغيير هناك يتبعه تغيير هنا.
// كل الأخطاء دفعة واحدة، ولكل حقل سبب الخطأ وكيف يُصلَح.

const profileFieldTitles = <String, String>{
  'full_name': 'الاسم الكامل', 'phone': 'رقم الجوال', 'whatsapp': 'رقم الواتساب', 'birth_date': 'تاريخ الميلاد', 'residence': 'المدينة الحالية',
  'qualification': 'المؤهل العلمي', 'specialization': 'التخصص', 'quran_memorized_parts': 'الأجزاء المحفوظة', 'quran_mastered_parts': 'الأجزاء المثبتة',
  'tajweed_courses': 'دورات الأحكام والتجويد', 'quran_ijazat': 'الإجازات القرآنية',
};

String _latin(String s) => s.replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) => String.fromCharCode(0x30 + (m[0]!.codeUnitAt(0) & 0xf)));

/// سبب رفض الرقم بالتحديد، أو null إن كان صالحاً
String? phoneProblem(String raw, String label) {
  final s = _latin(raw.trim());
  if (s.isEmpty) return '$label مطلوب. اكتبه مثل 0599123456 أو 00970599123456';
  if (RegExp(r'[^\d+\s\-().]').hasMatch(s)) return '$label فيه حروف أو رموز. اكتب الأرقام فقط، مثل 0599123456';
  if (normalizePhone(s).ok) return null;
  final digits = s.replaceAll(RegExp(r'\D'), '');
  final n = digits.length;
  if (digits.startsWith('05') && n != 10) return '$label ${n < 10 ? 'ناقص' : 'زائد'}: كتبت $n رقماً، والرقم الذي يبدأ بـ05 يتكون من 10 أرقام، مثل 0599123456';
  if (digits.startsWith('01') && n != 11) return '$label ${n < 11 ? 'ناقص' : 'زائد'}: كتبت $n رقماً، والرقم المصري الذي يبدأ بـ01 يتكون من 11 رقماً، مثل 01012345678';
  return '$label غير مفهوم. إن كان من خارج فلسطين ومصر فاكتبه برمز الدولة، مثل 00962791234567';
}

/// الصيغة التي ستُحفظ، ليتحقق المعلم من رمز الدولة: 00970599123456
String? savedPhonePreview(String raw) {
  final r = normalizePhone(_latin(raw));
  return r.ok && r.value != null ? '00${r.value!.substring(1)}' : null;
}

List<(String, String?)> parsePairs(String text) => [
      for (final line in text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty))
        () {
          final parts = line.split('|').map((x) => x.trim()).toList();
          final a = parts[0];
          final b = parts.length > 1 ? parts[1] : '';
          return a.isEmpty ? (b, null) : (a, b.isEmpty ? null : b);
        }(),
    ];

const _maxLengths = {'residence': 200, 'qualification': 300, 'specialization': 200, 'tajweed_courses': 4000, 'quran_ijazat': 4000};

/// [values]: ما كتبه المعلم لكل حقل. [today]: YYYY-MM-DD
({Map<String, String> errors, Map<String, dynamic> args}) checkTeacherProfile(Map<String, String> values, {required bool fullQuranMastered, required String today}) {
  String v(String k) => (values[k] ?? '').trim();
  final errors = <String, String>{};
  final name = v('full_name');
  if (name.isEmpty) {
    errors['full_name'] = 'الاسم الكامل مطلوب. اكتب اسمك كما تريده في التقارير والشهادات';
  } else if (name.length < 2 || name.length > 120) {
    errors['full_name'] = 'الاسم الكامل يجب أن يكون بين حرفين و120 حرفاً';
  }
  for (final k in ['phone', 'whatsapp']) {
    final p = phoneProblem(v(k), profileFieldTitles[k]!);
    if (p != null) errors[k] = p;
  }
  final birth = v('birth_date');
  if (birth.isNotEmpty && birth.compareTo(today) >= 0) {
    errors['birth_date'] = 'تاريخ الميلاد في المستقبل أو هو تاريخ اليوم. صحّح السنة';
  } else if (birth.isNotEmpty && birth.compareTo('1920-01-01') < 0) {
    errors['birth_date'] = 'سنة الميلاد قبل 1920. تأكد من كتابتها بأربعة أرقام، مثل 1990';
  }
  for (final k in ['quran_memorized_parts', 'quran_mastered_parts']) {
    if (v(k).isNotEmpty && !RegExp(r'^([0-9]|[12][0-9]|30)$').hasMatch(_latin(v(k)))) errors[k] = '${profileFieldTitles[k]}: اكتب عدداً صحيحاً من 0 إلى 30';
  }
  for (final e in _maxLengths.entries) {
    final n = v(e.key).length;
    if (n > e.value) errors[e.key] = '${profileFieldTitles[e.key]}: النص طويل ($n حرفاً)، والحد ${e.value} حرف. اختصره';
  }
  String? text(String k) => v(k).isEmpty ? null : v(k);
  return (
    errors: errors,
    args: {
      'p_full_name': name,
      'p_phone': normalizePhone(_latin(v('phone'))).value,
      'p_whatsapp': normalizePhone(_latin(v('whatsapp'))).value,
      'p_birth_date': text('birth_date'),
      'p_marital_status': text('marital_status'),
      'p_residence': text('residence'),
      'p_qualification': text('qualification'),
      'p_specialization': text('specialization'),
      'p_quran_memorized_parts': int.tryParse(_latin(v('quran_memorized_parts'))),
      'p_quran_mastered_parts': int.tryParse(_latin(v('quran_mastered_parts'))),
      'p_full_quran_mastered': fullQuranMastered,
      'p_tajweed_courses': [for (final (a, b) in parsePairs(v('tajweed_courses'))) {'courseName': a, 'issuer': b}],
      'p_quran_ijazat': [for (final (a, b) in parsePairs(v('quran_ijazat'))) {'title': a, 'sanad': b}],
    },
  );
}

const maxCvBytes = 5 * 1024 * 1024;
const cvMimeTypes = [
  'application/pdf', 'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'image/png', 'image/jpeg', 'image/webp',
];

String? cvProblem(String name, int size) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  if (!const ['pdf', 'doc', 'docx', 'png', 'jpg', 'jpeg', 'webp'].contains(ext)) return 'نوع الملف غير مقبول. ارفع السيرة الذاتية بصيغة PDF أو Word أو صورة (JPG أو PNG)';
  if (size == 0) return 'الملف فارغ. افتحه على جهازك وتأكد من محتواه ثم ارفعه';
  if (size > maxCvBytes) return 'حجم الملف ${(size / 1024 / 1024).toStringAsFixed(1)} ميجابايت، والحد 5 ميجابايت. صغّره أو احفظه بصيغة PDF ثم ارفعه';
  return null;
}
