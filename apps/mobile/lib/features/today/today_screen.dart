import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/offline_actions.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/night_session.dart';

/// «يومي»: اختيار اليوم ضمن نافذة المركز، وإقرار الحضور (D54)، وبطاقات الحلقات المستحقة والملغاة والمغلقة.
class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  bool _busy = false;

  /// الإقرار يُحفظ على الجهاز ويُرسل عند الاتصال (F2)، بمعرّف عملية ثابت فلا يتكرر (M2).
  Future<void> _acknowledge(Map<String, dynamic> day) async {
    setState(() => _busy = true);
    try {
      await ref.read(offlineActionsProvider).acknowledgeDay(day['date'] as String);
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate(Map<String, dynamic> day) async {
    final today = parseDate(day['today'])!;
    final min = parseDate(day['min_date'])!;
    final current = parseDate(day['date'])!;
    final picked = await showDatePicker(
      context: context,
      firstDate: min,
      lastDate: today,
      initialDate: current,
      helpText: 'اختر يوم العمل',
    );
    if (picked != null) {
      ref.read(recordingDayProvider.notifier).choose(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(teacherDayProvider);
    final me = ref.watch(meProvider).value;
    final bell = ref.watch(unreadNotificationsProvider).value ?? 0;
    final name = (me?['profile'] as Map?)?['full_name'] as String?;

    return Scaffold(
      body: RefreshIndicator(
        color: Brand.gold,
        onRefresh: () async {
          ref.invalidate(unreadNotificationsProvider);
          await ref.read(syncProvider.notifier).syncNow(force: true);
        },
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Stack(children: [
              AppHeader(title: 'يومي', bottom: 56, onBack: context.canPop() ? () => context.pop() : null, onAccount: () => context.push('/account'), onBell: () => context.push('/notifications'), bellCount: bell),
              Padding(
                padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 98, 16, 0),
                child: _WelcomeCard(
                  name: name,
                  date: day.value == null ? null : parseDate(day.value!['date']),
                  onPick: day.value == null ? null : () => _pickDate(day.value!),
                ),
              ),
            ]),
          ),
          ...day.when(
            loading: () => [const SliverFillRemaining(child: AsyncBody.loading())],
            error: (e, _) => [
              SliverFillRemaining(child: AsyncBody.error(e, onRetry: () => ref.read(syncProvider.notifier).syncNow(force: true))),
            ],
            data: (d) => _content(d),
          ),
        ]),
      ),
    );
  }

  List<Widget> _content(Map<String, dynamic> d) {
    final attendance = d['attendance'] as Map<String, dynamic>?;
    final enabled = d['work_enabled'] == true;
    final circles = (d['circles'] as List).cast<Map<String, dynamic>>();
    final cancelled = (d['cancelled_circles'] as List).cast<Map<String, dynamic>>();
    final weekly = ((d['weekly_circles'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final isToday = d['date'] == d['today'];
    final locked = d['locked'] == true;

    return [
      if (d['night_remaining'] != null)
        SliverPadding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 0), sliver: SliverToBoxAdapter(child: NightSessionCard(day: d))),
      if (locked)
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 0),
          sliver: SliverToBoxAdapter(
            child: _InfoStrip(
              icon: Icons.cloud_off_outlined,
              text: 'مضى 14 يوماً دون اتصال (D25): الإدخال متوقف حتى تتصل بالإنترنت وتتحدث البيانات. ما سجّلته محفوظ على الجهاز.',
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
        sliver: SliverToBoxAdapter(
          child: attendance == null
              ? (circles.isEmpty
                  ? const _InfoStrip(icon: Icons.event_busy_outlined, text: 'لا حلقات لك في هذا اليوم')
                  : locked
                      ? const SizedBox.shrink()
                      : _AcknowledgeCard(busy: _busy, isToday: isToday, onTap: () => _acknowledge(d)))
              : _AttendanceStrip(attendance),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 26, 16, 10),
        sliver: SliverToBoxAdapter(
          child: SectionHeading(
            kicker: 'جدولك التعليمي',
            title: isToday ? 'حلقات اليوم' : 'حلقات ${arabicDay(parseDate(d['date'])!)}',
            trailing: CountBadge('${circles.length + cancelled.length} ${circles.length + cancelled.length == 1 ? 'حلقة' : 'حلقات'}'),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        sliver: SliverList.list(children: [
          for (final c in circles)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Opacity(
                opacity: enabled ? 1 : 0.55,
                child: _CircleCard(
                  circle: c,
                  onTap: enabled ? () => context.push('/circle/${c['id']}') : null,
                ),
              ),
            ),
          for (final c in cancelled)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: _CancelledCard(c)),
        ]),
      ),
      // spec/101 (D245): الحلقات الأسبوعية لا تحتاج إقرار الحضور اليومي، وتُسجَّل مرة كل أسبوع
      if (weekly.isNotEmpty) ...[
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 10),
          sliver: SliverToBoxAdapter(child: SectionHeading(kicker: 'مرة كل أسبوع', title: 'الرصد الأسبوعي')),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          sliver: SliverList.list(children: [
            for (final c in weekly)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _CircleCard(circle: c, onTap: locked ? null : () => context.push('/circle/${c['id']}')),
              ),
          ]),
        ),
      ],
    ];
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({required this.name, required this.date, required this.onPick});
  final String? name;
  final DateTime? date;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Brand.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Brand.navy.withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name == null ? 'السلام عليكم' : 'السلام عليكم، أ. ${name!.split(' ').first}',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              const Text('نتمنى لك يوماً تعليمياً مباركاً', style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
          InkWell(
            onTap: onPick,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Brand.goldSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Brand.goldLight),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.calendar_today_outlined, size: 17, color: Brand.goldText),
                const SizedBox(width: 6),
                Text(date == null ? '...' : arabicDay(date!),
                    style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700, fontSize: 13)),
                const Icon(Icons.expand_more, size: 18, color: Brand.goldText),
              ]),
            ),
          ),
        ]),
      );
}

class _AcknowledgeCard extends StatelessWidget {
  const _AcknowledgeCard({required this.busy, required this.isToday, required this.onTap});
  final bool busy;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Brand.goldSoft.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Brand.goldLight),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Brand.white,
                shape: BoxShape.circle,
                border: Border.all(color: Brand.goldLight, width: 1.5),
              ),
              child: const Icon(Icons.check, color: Brand.goldText, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('بداية اليوم', style: TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w500)),
                Text('أقرّ حضورك أولاً', style: Theme.of(context).textTheme.titleLarge),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          const Text('بعد تسجيل حضورك ستظهر أسماء الطلاب، ويمكنك تسجيل حضورهم ورصد أعمالهم.',
              style: TextStyle(color: Brand.inkMuted, height: 1.6)),
          const SizedBox(height: 16),
          PrimaryButton(label: isToday ? 'أقرّ حضوري اليوم' : 'أقرّ حضوري لهذا اليوم', busy: busy, onPressed: onTap),
        ]),
      );
}

class _AttendanceStrip extends StatelessWidget {
  const _AttendanceStrip(this.a);
  final Map<String, dynamic> a;

  @override
  Widget build(BuildContext context) {
    final status = a['status'] as String? ?? 'present';
    final color = switch (status) { 'absent' => StatusColors.bad, 'excused' => StatusColors.info, _ => StatusColors.ok };
    final label = switch (status) {
      'absent' => 'سُجّلت غائباً في هذا اليوم',
      'excused' => 'سُجّلت معذوراً في هذا اليوم',
      _ => 'تم تسجيل حضورك',
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.bd),
      ),
      child: Row(children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: color.fg, shape: BoxShape.circle),
          child: const Icon(Icons.check, color: Brand.white, size: 18),
        ),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: color.fg, fontWeight: FontWeight.w700)),
          if (a['pending'] == true) Text('محفوظ على الجهاز، بانتظار الإرسال', style: TextStyle(color: color.fg, fontSize: 13)),
          if (hhmm(a['entered_at'] as String?).isNotEmpty)
            Text('الساعة ${hhmm(a['entered_at'] as String?)}', style: TextStyle(color: color.fg, fontSize: 13)),
        ]),
      ]),
    );
  }
}

class _InfoStrip extends StatelessWidget {
  const _InfoStrip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => CardBox(
        color: Brand.navyLight,
        child: Row(children: [
          Icon(icon, color: Brand.navy),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w500))),
        ]),
      );
}

class _CircleCard extends StatelessWidget {
  const _CircleCard({required this.circle, required this.onTap});
  final Map<String, dynamic> circle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final type = circle['type'] as String? ?? 'hifz';
    final closed = circle['closed'] == true;
    return CardBox(
      stripe: kindStripe(type),
      onTap: onTap,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(circle['name'] as String? ?? '', style: Theme.of(context).textTheme.titleMedium)),
              KindTag(type),
            ]),
            const SizedBox(height: 10),
            if (closed)
              const Row(children: [
                Icon(Icons.lock_outline, size: 17, color: Brand.inkMuted),
                SizedBox(width: 6),
                Expanded(child: Text('اليوم مغلق، التعديل للمشرف', style: TextStyle(color: Brand.inkMuted))),
              ])
            else if (circle.containsKey('next_due'))
              Text(
                circle['due'] == true
                    ? ((circle['days_overdue'] as num? ?? 0) > 0 ? 'متأخر ${circle['days_overdue']} يوماً: سجّل الأسبوع الآن' : 'حان موعد تسجيل الأسبوع')
                    : 'سُجّل هذا الأسبوع · التسجيل التالي ${circle['next_due']}',
                style: TextStyle(
                  color: circle['due'] == true ? StatusColors.warn.fg : Brand.inkMuted,
                  fontSize: 13,
                  fontWeight: circle['due'] == true ? FontWeight.w700 : FontWeight.w400,
                ),
              )
            else
              Text(type == 'course' ? 'اضغط لتسجيل حضور الطلاب وملاحظاتهم' : 'اضغط لتسجيل حضور الطلاب ورصد أعمالهم',
                  style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
          ]),
        ),
        const SizedBox(width: 10),
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.chevron_left, color: Brand.navy),
        ),
      ]),
    );
  }
}

class _CancelledCard extends StatelessWidget {
  const _CancelledCard(this.c);
  final Map<String, dynamic> c;

  @override
  Widget build(BuildContext context) => CardBox(
        color: Brand.paper,
        stripe: Brand.line,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c['name'] as String? ?? '',
              style: const TextStyle(color: Brand.inkMuted, fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('ملغاة اليوم${c['reason'] == null ? '' : ': ${c['reason']}'}',
              style: TextStyle(color: StatusColors.bad.fg, fontSize: 13, fontWeight: FontWeight.w500)),
        ]),
      );
}
