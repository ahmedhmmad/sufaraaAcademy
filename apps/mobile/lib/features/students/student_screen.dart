import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/texts.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../shell/top_bar.dart';
import 'students_screen.dart' show GuardianButton;
import '../../widgets/enrollment_state.dart';

/// صفحة الطالب للمعلم بتصميم Figma الثاني (D158 م-ب) وقواعد الويب: الترويسة بزرّي «نقل الطالب» (D154) و«تعديل»،
/// ثم البطاقات: البيانات والحساب (تفتح التعديل، D148)، وإنجاز الطالب مع «إرسال لولي الأمر» (D157)، والحضور (D153)،
/// والاختبارات، وترتيبه في الحلقة؛ و«سجل التقدم» يفتح خريطة الأجزاء والأعمال.
final appStudentProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) {
  ref.watch(dataVersionProvider);
  return ref.watch(apiProvider).teacherAppStudent(id);
});

class StudentScreen extends ConsumerWidget {
  const StudentScreen({super.key, required this.studentId, this.name});
  final String studentId;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appStudentProvider(studentId));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        automaticallyImplyLeading: false,
        titleSpacing: 8,
        title: TextButton.icon(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_forward, size: 18, color: Brand.navy),
          label: const Text('العودة للطلاب', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
        ),
      ),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(appStudentProvider(studentId))),
        data: (d) => RefreshIndicator(
          color: Brand.gold,
          onRefresh: () => ref.refresh(appStudentProvider(studentId).future),
          child: ListView(padding: const EdgeInsets.fromLTRB(17, 4, 17, 28), children: _cards(context, ref, d)),
        ),
      ),
    );
  }

  List<Widget> _cards(BuildContext context, WidgetRef ref, Map<String, dynamic> d) {
    final st = d['student'] as Map<String, dynamic>;
    final details = (d['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    final progress = (d['progress'] as Map?)?['progress'] as Map<String, dynamic>?;
    final att = (d['attendance'] as Map?)?.cast<String, dynamic>();
    final enrollments = (d['enrollments'] as List? ?? const []).cast<Map<String, dynamic>>();
    final main = enrollments.firstOrNull;
    final transfers = (d['transfers'] as List? ?? const []).cast<Map<String, dynamic>>();
    final openTransfer = transfers.any((r) => r['kind'] != 'join' && (r['status'] == 'pending' || r['status'] == 'pending_target'));
    final rank = d['rank'] as Map<String, dynamic>?;
    final exams = d['exams'] as Map<String, dynamic>? ?? const {};
    final last = exams['last'] as Map<String, dynamic>?;

    final monthNew = (d['month_new_quarters'] as num?) ?? 0;
    final planQ = details['month_plan'] as num?;
    final planDone = (details['plan_done'] as num?) ?? monthNew;
    final planPct = planQ != null && planQ > 0 ? (planDone / planQ * 100).round() : null;
    final attTotal = att == null ? 0 : ['present', 'late', 'absent', 'excused'].fold<num>(0, (n, k) => n + ((att[k] as num?) ?? 0));
    final attPct = att != null && attTotal > 0 ? '${(((att['present'] as num? ?? 0) + (att['late'] as num? ?? 0)) / attTotal * 100).round()}%' : '—';
    final course = main?['type'] == 'course';
    final studentId = st['id'] as String;

    return [
      // الترويسة: الاسم والقسم والبرنامج، وزرّا النقل والتعديل
      Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: [Brand.navy, Brand.navyDeep]),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(st['name'] as String? ?? '', style: const TextStyle(color: Brand.goldLight, fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: course ? 'قسم الدورات' : 'قسم التحفيظ'),
              const TextSpan(text: ' · ', style: TextStyle(color: Brand.goldLight)),
              TextSpan(text: main == null ? '—' : (course ? main['course_name'] ?? main['circle'] : main['program_name'] ?? 'تحفيظ') as String, style: const TextStyle(color: Brand.goldSoft)),
            ]),
            style: const TextStyle(color: Brand.navyLight, fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          Row(children: [
            if (enrollments.isNotEmpty)
              Expanded(
                child: OutlinedButton(
                  onPressed: () => context.push('/student/$studentId/transfer'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Brand.goldLight,
                    side: const BorderSide(color: Brand.goldLight, width: 1.5),
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(openTransfer ? 'طلب نقل قائم' : 'نقل الطالب', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            if (enrollments.isNotEmpty) const SizedBox(width: 10),
            Expanded(child: _GoldButton(label: 'تعديل', onTap: () => context.push('/student/$studentId/edit'))),
          ]),
        ]),
      ),
      if (progress?['juz_completion_pending'] == true) ...[
        const SizedBox(height: 12),
        CardBox(
          color: Brand.goldSoft,
          child: Text(
            'بلغ حد الجزء ${progress!['current_juz']}: يحتاج تأكيد الإتمام من شاشة تسجيل الحفظ.',
            style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700),
          ),
        ),
      ],
      // D243: حالة التسجيل في كل حلقة، ويغيّرها المعلم مباشرة (يُبلَّغ المشرف)
      for (final e in enrollments) ...[
        const SizedBox(height: 12),
        CardBox(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('حالة التسجيل في ${e['circle'] ?? ''}', style: const TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
                Text(enrollmentStateLabels[enrollmentStateKey(e)] ?? 'مسجّل',
                    style: const TextStyle(color: Brand.navy, fontSize: 15, fontWeight: FontWeight.w700)),
                if (e['expected_return'] != null) Text('العودة المتوقَّعة: ${e['expected_return']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
              ]),
            ),
            TextButton(
              onPressed: () => showEnrollmentStateSheet(context, ref,
                  circleId: e['circle_id'] as String, student: {...e, 'enrollment_id': e['id'], 'name': st['name'] ?? st['full_name']}),
              child: const Text('تغيير الحالة', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      _Card(
        title: 'البيانات والحساب',
        icon: Icons.person_outline,
        onTap: () => context.push('/student/$studentId/edit'),
        rows: [
          ('الحلقة', enrollments.map((e) => e['circle']).join('، ').ifEmpty('—'), false),
          ('المركز', st['center'] as String? ?? '—', false),
          ('اسم الدخول', st['username'] as String? ?? '—', true),
          ('رقم الطالب', phoneShow(details['whatsapp'] as String?, details['whatsapp_last4'] as String?), true),
          ('رقم ولي الأمر', phoneShow(details['guardian_phone'] as String?, details['guardian_phone_last4'] as String?), true),
        ],
      ),
      _Card(
        title: 'إنجاز الطالب',
        icon: Icons.menu_book_outlined,
        onTap: () => context.push('/student/$studentId/progress', extra: <String, String?>{'name': st['name'] as String?}),
        top: planPct == null
            ? null
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${pagesOf(planDone)} من ${pagesOf(planQ!)} صفحة · $planPct%',
                    style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                GoldTrack(planPct / 100, height: 6),
                const SizedBox(height: 10),
              ]),
        rows: [
          ('الجزء الحالي', '${progress?['current_juz'] ?? '—'}', false),
          ('الحفظ الكلي', progress == null ? '—' : formatQuarters((progress['total_new_quarters'] as num?) ?? 0), false),
          ('حفظ الشهر', formatQuarters(monthNew), false),
          ('الحضور', attPct, false),
          ('خطة الشهر', planQ == null ? '—' : formatQuarters(planQ), false),
        ],
        footer: d['guardian'] == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 10),
                child: GuardianButton(studentId: studentId, initial: (d['guardian'] as Map).cast<String, dynamic>()),
              ),
      ),
      _Card(
        title: 'الحضور',
        icon: Icons.schedule,
        rows: attTotal == 0
            ? [('الحضور', 'لا حضور مسجَّل بعد', false)]
            : [
                ('حاضر', '${att!['present'] ?? 0}', false),
                ('غائب', '${att['absent'] ?? 0}', false),
                ('النسبة (30 يوماً)', attPct, false),
              ],
      ),
      _Card(
        title: 'الاختبارات',
        icon: Icons.fact_check_outlined,
        rows: [
          ('المعتمدة', '${exams['count'] ?? 0}', false),
          ('آخر نتيجة', last == null ? '—' : '${last['title']}: ${last['grade'] ?? last['total']}', false),
        ],
      ),
      _Card(
        title: 'ترتيبه في الحلقة',
        icon: Icons.star_outline_rounded,
        child: Center(
          child: rank == null
              ? const Text('—', style: TextStyle(color: Brand.inkMuted))
              : Text.rich(TextSpan(children: [
                  TextSpan(text: '${rank['rank']}', style: const TextStyle(color: Brand.navy, fontSize: 40, fontWeight: FontWeight.w800)),
                  TextSpan(text: '  من ${rank['total']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 16, fontWeight: FontWeight.w700)),
                ])),
        ),
      ),
    ];
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _GoldButton extends StatelessWidget {
  const _GoldButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(gradient: Brand.goldGradient, borderRadius: BorderRadius.circular(12)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 42,
              child: Center(child: Text(label, style: const TextStyle(color: Brand.navyDeep, fontWeight: FontWeight.w800))),
            ),
          ),
        ),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.icon, this.rows = const [], this.onTap, this.top, this.footer, this.child});
  final String title;
  final IconData icon;
  final List<(String, String, bool)> rows;
  final VoidCallback? onTap;
  final Widget? top;
  final Widget? footer;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SoftCard(
          onTap: onTap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(title, style: const TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800))),
              if (onTap != null) const Icon(Icons.chevron_left, color: Brand.inkMuted),
              const SizedBox(width: 6),
              IconTile(icon, gold: true),
            ]),
            const SizedBox(height: 10),
            ?top,
            for (final (label, value, ltr) in rows)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
                child: Row(children: [
                  Text(label, style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(value,
                        textAlign: ltr ? TextAlign.left : TextAlign.end,
                        textDirection: ltr ? TextDirection.ltr : null,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700, fontSize: 14)),
                  ),
                ]),
              ),
            ?child,
            ?footer,
          ]),
        ),
      );
}
