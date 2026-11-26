// D186 (spec/79): بيانات «افتتاح حلقة تحفيظ» ← معاملات teacher_open_circle، بقواعد الويب نفسها (lib/teacher-open-circle.ts).

/// أيام الأسبوع بترتيب الأسبوع المحلي (ISO: الإثنين 1 ... الأحد 7)، كـ WEEKDAYS_ORDERED في الويب.
const weekdaysOrdered = <(int, String)>[
  (6, 'السبت'),
  (7, 'الأحد'),
  (1, 'الإثنين'),
  (2, 'الثلاثاء'),
  (3, 'الأربعاء'),
  (4, 'الخميس'),
  (5, 'الجمعة'),
];

const deliveryModes = {'in_person': 'وجاهي', 'online': 'أونلاين', 'hybrid': 'وجاهي وأونلاين'};

/// يعيد المعاملات، أو أسماء الحقول الناقصة أو الخاطئة للعرض.
({Map<String, dynamic>? args, List<String> fields}) openCircleArgs({
  required String? center,
  required String? program,
  required String name,
  required String gender,
  required String level,
  required String capacity,
  required Iterable<String> programs,
  required Iterable<int> weekdays,
  required String deliveryMode,
  required String location,
  required String meetingLink,
  required String opId,
}) {
  final bad = <String>[];
  final n = name.trim();
  final capRaw = capacity.trim();
  final cap = capRaw.isEmpty ? null : int.tryParse(capRaw);
  final link = meetingLink.trim();
  if (center == null || center.isEmpty) bad.add('المركز');
  if (n.length < 2) bad.add('اسم الحلقة');
  if (!const ['m', 'f', 'mixed'].contains(gender)) bad.add('الجنس');
  if (capRaw.isNotEmpty && (cap == null || cap < 1 || cap > 500)) bad.add('السعة');
  if (programs.isEmpty) bad.add('برامج الحلقة');
  if (weekdays.any((d) => d < 1 || d > 7)) bad.add('أيام الحلقة');
  if (!deliveryModes.containsKey(deliveryMode)) bad.add('طريقة الانعقاد');
  if (link.isNotEmpty && !RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(link)) bad.add('رابط اللقاء');
  if (bad.isNotEmpty) return (args: null, fields: bad);
  return (
    args: {
      'p_center': center,
      'p_name': n,
      'p_program': (program == null || program.isEmpty) ? null : program,
      'p_gender': gender,
      'p_level': level.trim().isEmpty ? null : level.trim(),
      'p_capacity': cap,
      'p_programs': programs.toSet().toList(),
      'p_weekdays': (weekdays.toSet().toList()..sort()),
      'p_delivery_mode': deliveryMode,
      'p_location': location.trim().isEmpty ? null : location.trim(),
      'p_meeting_link': link.isEmpty ? null : link,
      'p_client_op_id': opId,
    },
    fields: const <String>[],
  );
}
