import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/texts.dart';
import '../../data/outbox_op.dart' show ymd;
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../home/home_screen.dart' show StudentAvatar;
import '../shell/top_bar.dart';
import '../../widgets/enrollment_state.dart';

/// «طلابي» بتصميم Figma الثاني (D158): بحث بالاسم، ومرشحات (الكل، يحتاج مراجعة = تنبيه الخطة D147،
/// نشطون = D150)، وبطاقة لكل طالب بتقدم خطة الشهر، و«تسجيل الحفظ» و«إرسال لولي الأمر» (D157).
class StudentsScreen extends ConsumerStatefulWidget {
  const StudentsScreen({super.key, this.filter});
  final String? filter;

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

enum _Filter { all, review, active, paused, lapsed }

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  String _q = '';
  late _Filter _filter = _from(widget.filter);
  String? _circle;

  static _Filter _from(String? f) => f == 'review' ? _Filter.review : f == 'active' ? _Filter.active : _Filter.all;

  @override
  void didUpdateWidget(StudentsScreen old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter && widget.filter != null) setState(() => _filter = _from(widget.filter));
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appStudentsProvider);
    return Scaffold(
      appBar: const TopBar(subtitle: 'الطلاب'),
      floatingActionButton: FloatingActionButton.extended(
        // D297: من صفّى بحلقة أو دورة يضيف إليها مباشرة
        onPressed: () => context.push(_circle == null ? '/student/new' : '/student/new?circle=$_circle'),
        backgroundColor: Brand.gold,
        foregroundColor: Brand.navy,
        icon: const Icon(Icons.add),
        label: const Text('إضافة طالب', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(appStudentsProvider)),
        data: (rows) {
          if (rows == null) return const AsyncBody.empty('قائمة الطلاب تظهر عند الاتصال بالإنترنت. رصد اليوم يعمل من «ابدأ حلقة اليوم» دون اتصال.');
          final circles = <String, String>{for (final r in rows) r['circle_id'] as String: r['circle'] as String? ?? ''};
          final inCircle = rows.where((r) => _circle == null || r['circle_id'] == _circle).toList();
          final review = inCircle.where((r) => r['alert'] != null).length;
          final active = inCircle.where((r) => r['active_month'] == true).length;
          // D243: المتوقفون والمنقطعون
          final paused = inCircle.where((r) => r['attendance_state'] == 'paused').length;
          final lapsed = inCircle.where((r) => r['attendance_state'] == 'lapsed').length;
          final q = _q.trim();
          final shown = inCircle
              .where((r) => q.isEmpty || (r['name'] as String? ?? '').contains(q))
              .where((r) => switch (_filter) { _Filter.review => r['alert'] != null, _Filter.active => r['active_month'] == true, _Filter.paused => r['attendance_state'] == 'paused', _Filter.lapsed => r['attendance_state'] == 'lapsed', _ => true })
              .toList();
          return RefreshIndicator(
            color: Brand.gold,
            onRefresh: () => ref.refresh(appStudentsProvider.future),
            child: ListView(padding: const EdgeInsets.fromLTRB(17, 18, 17, 96), children: [
              PageTitle(
                kicker: circles.length == 1 ? circles.values.first : 'حلقاتي',
                title: 'طلابي',
              ),
              _Search(onChanged: (v) => setState(() => _q = v)),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _Chip('الكل ${inCircle.length}', _filter == _Filter.all, () => setState(() => _filter = _Filter.all)),
                  _Chip('يحتاج مراجعة $review', _filter == _Filter.review, () => setState(() => _filter = _Filter.review)),
                  _Chip('نشطون $active', _filter == _Filter.active, () => setState(() => _filter = _Filter.active)),
                  if (paused > 0) _Chip('متوقفون $paused', _filter == _Filter.paused, () => setState(() => _filter = _Filter.paused)),
                  if (lapsed > 0) _Chip('منقطعون $lapsed', _filter == _Filter.lapsed, () => setState(() => _filter = _Filter.lapsed)),
                  if (circles.length > 1) ...[
                    Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 6), color: Brand.line),
                    for (final c in circles.entries)
                      _Chip(c.value, _circle == c.key, () => setState(() => _circle = _circle == c.key ? null : c.key)),
                  ],
                ]),
              ),
              const SizedBox(height: 14),
              if (shown.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 40), child: AsyncBody.empty('لا طلاب بهذا البحث'))
              else
                for (final s in shown) Padding(padding: const EdgeInsets.only(bottom: 10), child: _StudentCard(s)),
            ]),
          );
        },
      ),
    );
  }
}

class _Search extends StatelessWidget {
  const _Search({required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: 'ابحث عن طالب بالاسم...',
          prefixIcon: const Icon(Icons.search, color: Brand.inkMuted),
          filled: true,
          fillColor: Brand.white,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Brand.line)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Brand.line)),
        ),
      );
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.active, this.onTap);
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: active ? Brand.navy : Brand.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: active ? Brand.navy : Brand.line),
            ),
            child: Text(label, style: TextStyle(color: active ? Brand.white : Brand.inkMuted, fontSize: 13, fontWeight: FontWeight.w600)),
          ),
        ),
      );
}

class _StudentCard extends ConsumerWidget {
  const _StudentCard(this.s);
  final Map<String, dynamic> s;

  /// «تسجيل الحفظ»: رصد اليوم في حلقته، بعد إقرار المعلم (D54)؛ يعمل دون اتصال من اللقطة
  void _record(BuildContext context, WidgetRef ref) {
    final day = ref.read(teacherDayProvider).value;
    final circles = ((day?['circles'] as List?) ?? const []).cast<Map<String, dynamic>>();
    if (day == null || day['work_enabled'] != true) {
      showToast(context, circles.isEmpty ? 'لا حلقة لك اليوم' : 'سجّل حضورك أولاً من الرئيسية', error: true);
      return;
    }
    if (!circles.any((c) => c['id'] == s['circle_id'])) {
      showToast(context, 'لا موعد لحلقة ${s['circle']} اليوم', error: true);
      return;
    }
    s['circle_type'] == 'course' ? context.push('/circle/${s['circle_id']}') : context.push('/circle/${s['circle_id']}/work/${s['student_id']}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = s['name'] as String? ?? '';
    final course = s['circle_type'] == 'course';
    final juz = s['current_juz'];
    final plan = (s['plan_quarters'] as num?) ?? 0;
    final done = (s['done_quarters'] as num?) ?? 0;
    final pct = plan > 0 ? (done / plan * 100).round() : null;
    final sub = [
      if (!course && juz != null) 'الجزء $juz',
      s['circle'] as String? ?? '',
      if (s['active_month'] == true) 'نشط',
    ].join(' · ');
    return SoftCard(
      padding: const EdgeInsets.all(14),
      onTap: () => context.push('/student/${s['student_id']}', extra: <String, String?>{'name': name, 'subtitle': sub}),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          StudentAvatar(name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(color: Brand.navy, fontSize: 15, fontWeight: FontWeight.w700)),
              Text(sub, style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
              EnrollmentStateTag(s),
            ]),
          ),
          const Icon(Icons.chevron_left, color: Brand.inkMuted),
        ]),
        if (!course || plan > 0) ...[
          const SizedBox(height: 13),
          Row(children: [
            const Expanded(child: Text('تقدم خطة الشهر', style: TextStyle(color: Brand.inkMuted, fontSize: 12))),
            Text(pct == null ? 'لا خطة لهذا الشهر' : '$pct%',
                style: TextStyle(color: pct == null ? Brand.inkMuted : Brand.navy, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          GoldTrack(pct == null ? 0 : pct / 100, height: 5),
          if (!course && (s['month_new_quarters'] as num? ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('حفظ هذا الشهر: ${pagesOf(s['month_new_quarters'] as num)} صفحة', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
            ),
        ],
        if (s['alert'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Icon(Icons.error_outline, size: 16, color: StatusColors.warn.fg),
              const SizedBox(width: 5),
              Text('خطته تحتاج إلى مراجعة', style: TextStyle(color: StatusColors.warn.fg, fontSize: 12, fontWeight: FontWeight.w700)),
            ]),
          ),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 4,
            child: OutlinedButton.icon(
              onPressed: () => _record(context, ref),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(40),
                foregroundColor: Brand.goldText,
                backgroundColor: Brand.goldSoft,
                side: const BorderSide(color: Brand.gold),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.menu_book_outlined, size: 16),
              label: Text(course ? 'تسجيل الحضور' : 'تسجيل الحفظ', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 7),
          // تبويب الطلاب: الإنجاز اليومي لولي الأمر (D185)؛ وصفحة الطالب ترسل الشهري
          Expanded(
            flex: 5,
            child: GuardianButton(studentId: s['student_id'] as String, initial: s['guardian'] as Map<String, dynamic>?, dailyCircle: s['circle_id'] as String?),
          ),
        ]),
      ]),
    );
  }
}

/// «إرسال لولي الأمر» من رقم الأكاديمية عبر الطابور، فيصل مع دورة المؤقّت التالية (خلال 5 دقائق):
/// ملخص الشهر (D157، صفحة الطالب)، أو إنجاز اليوم حين يُمرَّر [dailyCircle] (D185، تبويب الطلاب).
/// لا يرسل إن أُوقف الإرسال في الإعدادات أو لا رقم لولي الأمر أو ينتظر إرسالاً سابقاً، ويبيّن السبب؛
/// والضغط عليه لا يفتح صفحة الطالب أبداً. لا يظهر لطالب لا يملكه المعلم.
class GuardianButton extends ConsumerStatefulWidget {
  const GuardianButton({super.key, required this.studentId, required this.initial, this.dailyCircle});
  final String studentId;
  final Map<String, dynamic>? initial;
  final String? dailyCircle;

  @override
  ConsumerState<GuardianButton> createState() => _GuardianButtonState();
}

class _GuardianButtonState extends ConsumerState<GuardianButton> {
  late Map<String, dynamic>? _s = widget.initial;
  bool _busy = false;

  @override
  void didUpdateWidget(GuardianButton old) {
    super.didUpdateWidget(old);
    if (old.initial != widget.initial) _s = widget.initial;
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final daily = widget.dailyCircle;
      if (daily != null) {
        await ref.read(apiProvider).queueGuardianSummary(widget.studentId, daily, ymd(DateTime.now()));
        if (mounted) showToast(context, 'سيُرسل التقرير اليومي لولي الأمر من رقم الأكاديمية (إن سُجّل له حضور أو حفظ اليوم)');
        return;
      }
      final r = await ref.read(apiProvider).queueGuardianMonthly(widget.studentId);
      setState(() => _s = {..._s!, 'last': {'status': r['status'], 'due_at': r['due_at'], 'sent_at': null, 'error': null}});
      if (mounted) showToast(context, 'سيُرسل التقرير الشهري لولي الأمر خلال دقائق من رقم الأكاديمية');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    final daily = widget.dailyCircle != null;
    // حالة «آخر إرسال» للشهري؛ واليومي يُدرج متى ضُغط (الطابور يدمج الإرسالين في رسالة واحدة)
    final last = daily ? null : s['last'] as Map<String, dynamic>?;
    final waiting = last?['status'] == 'pending' || last?['status'] == 'sending';
    final enabled = s['enabled'] == true && s['has_phone'] == true && !waiting && !_busy;
    final note = s['enabled'] != true
        ? 'موقوف في الإعدادات'
        : s['has_phone'] != true
            ? 'لا رقم لولي الأمر'
            : waiting
                ? 'سيُرسل خلال دقائق'
                : last?['status'] == 'sent' && last?['sent_at'] != null
                    ? 'آخر إرسال ${hhmm(last!['sent_at'] as String?)} ${_dm(last['sent_at'] as String)}'
                    : last?['status'] == 'failed'
                        ? 'تعذّر الإرسال'
                        : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Opacity(
        opacity: enabled ? 1 : 0.55,
        child: OutlinedButton.icon(
          // دائماً يلتقط الضغطة (المعطَّل كان يمررها للبطاقة فتُفتح صفحة الطالب)
          onPressed: _busy ? () {} : enabled ? _send : () => showToast(context, note ?? 'لا يمكن الإرسال الآن', error: true),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(40),
            foregroundColor: StatusColors.ok.fg,
            disabledForegroundColor: StatusColors.ok.fg,
            backgroundColor: StatusColors.ok.bg,
            side: BorderSide(color: StatusColors.ok.bd),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: _busy
              ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: StatusColors.ok.fg))
              : const Icon(Icons.chat_outlined, size: 16),
          label: Text(daily ? 'إرسال التقرير اليومي' : 'إرسال التقرير الشهري', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ),
      ),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(note, textAlign: TextAlign.center, style: const TextStyle(color: Brand.inkMuted, fontSize: 11)),
        ),
    ]);
  }

  static String _dm(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    return t == null ? '' : '${t.day}/${t.month}';
  }
}
