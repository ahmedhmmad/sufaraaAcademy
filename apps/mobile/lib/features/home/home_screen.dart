import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors.dart';
import '../../core/offline_actions.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../core/texts.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/night_session.dart';
import '../circles/open_circle_screen.dart' show openCircleOptionsProvider;
import '../shell/top_bar.dart';

/// رئيسية المعلم بتصميم Figma الثاني (D158) وقواعد الويب (D149، D151، D153):
/// الترحيب بالاسم الأول والأخير والتاريخين، و«سجّل حضورك» تحت الاسم، وموعد الحلقة القادمة، والآية؛
/// ثم «ابدأ حلقة اليوم» (لا يُفعَّل قبل الإقرار، والمنع نفسه في الخادم D54)، ثم الأرقام ونسبة إنجازي،
/// ثم إنجازي هذا اليوم برسالة واتساب لجروب المركز، ثم من يحتاج انتباهك.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _busy = false;

  Future<void> _acknowledge(String date) async {
    setState(() => _busy = true);
    try {
      await ref.read(offlineActionsProvider).acknowledgeDay(date);
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider).value;
    // قبل وصول me() من الخادم: آخر اسم محفوظ على الجهاز، فلا ينتظر الترحيب الشبكة
    final profile = (me?['profile'] as Map?) ?? ref.watch(cachedProfileProvider).value ?? const {};
    final day = ref.watch(teacherDayProvider);
    final home = ref.watch(appHomeProvider);
    final h = home.value;
    final center = (((h?['home'] as Map?)?['circles'] as List?)?.cast<Map>().firstOrNull)?['center'] as String?;

    return Scaffold(
      appBar: TopBar(subtitle: center ?? 'الرئيسية'),
      body: RefreshIndicator(
        color: Brand.gold,
        onRefresh: () async {
          ref.invalidate(unreadNotificationsProvider);
          await ref.read(syncProvider.notifier).syncNow(force: true);
          ref.invalidate(appHomeProvider);
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(17, 18, 17, 28), children: [
          day.when(
            loading: () => const SizedBox(height: 220, child: AsyncBody.loading()),
            error: (e, _) => SizedBox(height: 260, child: AsyncBody.error(e, onRetry: () => ref.read(syncProvider.notifier).syncNow(force: true))),
            data: (d) => Column(children: [
              NightSessionCard(day: d),
              _Welcome(
                name: profile['full_name'] as String? ?? '',
                gender: profile['gender'] as String?,
                day: d,
                home: h,
                busy: _busy,
                onAcknowledge: () => _acknowledge(d['date'] as String),
              ),
              const SizedBox(height: 14),
              _NextStep(day: d),
              _WeeklyReminder(day: d),
              const SizedBox(height: 14),
              SizedBox(width: double.infinity, child: OutlineBtn(label: 'بياناتي', icon: Icons.contact_page_outlined, onPressed: () => context.push('/my-profile'))),
            ]),
          ),
          const SizedBox(height: 22),
          if (home.hasError)
            AsyncBody.error(home.error!, onRetry: () => ref.invalidate(appHomeProvider))
          else if (h == null && !home.isLoading)
            const _Strip(icon: Icons.cloud_off_outlined, text: 'أرقام الحلقة تظهر عند الاتصال بالإنترنت. الإقرار ورصد الطلاب يعملان دون اتصال.')
          else if (h != null) ...[
            // D186: بلا حلقة يفتتح حلقة تحفيظ لمن له الصلاحية
            if ((((h['home'] as Map?)?['circles'] as List?) ?? const []).isEmpty && (ref.watch(openCircleOptionsProvider).value?.isNotEmpty ?? false)) ...[
              CardBox(
                color: Brand.goldSoft,
                stripe: Brand.gold,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('ليست لك حلقة بعد. افتتح حلقة تحفيظ ثم أضف طلابها.', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  PrimaryButton(label: 'افتتاح حلقة تحفيظ', icon: Icons.add_circle_outline, onPressed: () => context.push('/open-circle')),
                ]),
              ),
              const SizedBox(height: 16),
            ],
            _Stats(h),
            const SizedBox(height: 16),
            _MyProgress(h),
            const SizedBox(height: 16),
            _Today(h, teacher: profile['full_name'] as String? ?? '', teacherGender: profile['gender'] as String?),
            const SizedBox(height: 16),
            _Attention(h),
          ] else
            const SizedBox(height: 120, child: AsyncBody.loading()),
        ]),
      ),
    );
  }
}

/// وقت تسجيل الحضور بتوقيت المركز (D151): ISO بتوقيت UTC مع فرق المركز من الخادم، وإلا توقيت الجهاز
String _centerTime(String? iso, Map<String, dynamic>? home) {
  final t = iso == null ? null : DateTime.tryParse(iso);
  if (t == null) return '';
  final offset = (home?['utc_offset_min'] as num?)?.toInt();
  final local = offset == null ? t.toLocal() : t.toUtc().add(Duration(minutes: offset));
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.name, required this.gender, required this.day, required this.home, required this.busy, required this.onAcknowledge});
  final String name;
  final String? gender;
  final Map<String, dynamic> day;
  final Map<String, dynamic>? home;
  final bool busy;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final date = day['date'] as String;
    final title = gender == 'f' ? 'أستاذة ' : gender == 'm' ? 'أستاذ ' : '';
    final next = home?['next_session'] as Map<String, dynamic>?;
    final att = day['attendance'] as Map<String, dynamic>?;
    final circles = (day['circles'] as List? ?? const []);
    final locked = day['locked'] == true;
    final isToday = day['date'] == day['today'];

    Widget attendance;
    if (att != null) {
      final status = att['status'] as String? ?? 'present';
      final label = switch (status) {
        'excused' => 'معذور اليوم',
        'absent' => 'سُجّلت غائباً اليوم',
        // بلا وقت معروف (لقطة قديمة): «سُجّل حضورك» دون كلمة «الساعة» معلّقة
        _ => switch (_centerTime(att['entered_at'] as String?, home)) { '' => 'سُجّل حضورك', final t => 'سُجّل حضورك الساعة $t' },
      };
      final color = status == 'absent' ? StatusColors.bad : StatusColors.ok;
      // بعرض البطاقة ومتوسَّط كزر «سجّل حضورك» قبله (D185)
      attendance = Container(
        height: 48,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: color.fg.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.bd.withValues(alpha: 0.7), width: 2),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.check, color: Brand.white, size: 20),
          const SizedBox(width: 8),
          Flexible(child: Text(label, style: const TextStyle(color: Brand.white, fontWeight: FontWeight.w800, fontSize: 15))),
          if (att['pending'] == true) ...[const SizedBox(width: 8), const Icon(Icons.cloud_upload_outlined, color: Brand.goldLight, size: 18)],
        ]),
      );
    } else if (circles.isEmpty) {
      attendance = Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Brand.white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
        child: const Text('لا حلقة منعقدة لك اليوم', style: TextStyle(color: Brand.white, fontWeight: FontWeight.w700)),
      );
    } else if (locked) {
      attendance = const Text('مضى 14 يوماً دون اتصال: الإدخال متوقف حتى تتصل بالإنترنت.', style: TextStyle(color: Brand.goldLight, fontSize: 13));
    } else {
      attendance = SizedBox(
        width: double.infinity,
        child: PrimaryButton(label: isToday ? 'سجّل حضورك' : 'سجّل حضورك لهذا اليوم', busy: busy, onPressed: onAcknowledge),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(25),
        gradient: const LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: [Brand.navy, Brand.navyDeep]),
        boxShadow: [BoxShadow(color: Brand.navy.withValues(alpha: 0.18), blurRadius: 30, offset: const Offset(0, 18))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.calendar_today_outlined, size: 15, color: Brand.goldLight),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: gregorianDayLine(date)),
                const TextSpan(text: '  الموافق ', style: TextStyle(color: Brand.goldLight)),
                TextSpan(text: hijriLine(date)),
              ]),
              style: const TextStyle(color: Brand.white, fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        Text('السلام عليكم ورحمة الله وبركاته', style: TextStyle(color: Brand.white.withValues(alpha: 0.8), fontSize: 13)),
        const SizedBox(height: 4),
        Text('أهلاً بك، $title${shortName(name)}',
            style: const TextStyle(color: Brand.goldLight, fontSize: 25, fontWeight: FontWeight.w800, height: 1.35)),
        Text('نسأل الله لك يوماً مباركاً مع طلابك', style: TextStyle(color: Brand.white.withValues(alpha: 0.85), fontSize: 13)),
        const SizedBox(height: 14),
        attendance,
        if (next != null) ...[
          const SizedBox(height: 16),
          Container(height: 1, color: Brand.white.withValues(alpha: 0.14)),
          const SizedBox(height: 14),
          Row(children: [
            const Icon(Icons.schedule, color: Brand.goldLight, size: 19),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('موعد الحلقة القادمة', style: TextStyle(color: Brand.white.withValues(alpha: 0.75), fontSize: 11)),
              Text(
                sessionLabel(inDays: (next['in_days'] as num).toInt(), date: next['date'] as String, time: next['time'] as String?),
                style: const TextStyle(color: Brand.white, fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ]),
          ]),
        ],
        const SizedBox(height: 16),
        Container(height: 1, color: Brand.white.withValues(alpha: 0.14)),
        const SizedBox(height: 10),
        const Center(
          child: Text('وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا',
              style: TextStyle(color: Brand.goldLight, fontSize: 24, fontWeight: FontWeight.w800, height: 1.8)),
        ),
      ]),
    );
  }
}

/// spec/101 (D245): تذكير الحلقات الأسبوعية التي حان موعد تسجيلها (يوم حر بعد 7 أيام من آخر تسجيل).
class _WeeklyReminder extends StatelessWidget {
  const _WeeklyReminder({required this.day});
  final Map<String, dynamic> day;

  @override
  Widget build(BuildContext context) {
    final due = ((day['weekly_circles'] as List?) ?? const []).cast<Map<String, dynamic>>().where((c) => c['due'] == true).toList();
    if (due.isEmpty || day['locked'] == true) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(children: [
        for (final c in due)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CardBox(
              color: Brand.goldSoft,
              onTap: () => context.push('/circle/${c['id']}'),
              child: Row(children: [
                const Icon(Icons.notifications_active_outlined, color: Brand.goldText),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('حان تسجيل أسبوع «${c['name']}»', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
                    Text((c['days_overdue'] as num? ?? 0) > 0 ? 'متأخر ${c['days_overdue']} يوماً' : 'سجّل حضور الأسبوع وإنجازه',
                        style: const TextStyle(color: Brand.goldText, fontSize: 13)),
                  ]),
                ),
                const Icon(Icons.chevron_left, color: Brand.navy),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// «خطوتك التالية: ابدأ حلقة اليوم». معطَّل بلا معالج قبل الإقرار، والخادم يمنع الرصد أيضاً (D54، D151)
class _NextStep extends StatelessWidget {
  const _NextStep({required this.day});
  final Map<String, dynamic> day;

  @override
  Widget build(BuildContext context) {
    final circles = (day['circles'] as List? ?? const []).cast<Map<String, dynamic>>();
    final canStart = day['work_enabled'] == true && circles.isNotEmpty;
    // دائماً إلى شاشة اليوم: فيها اختيار التاريخ حتى لمعلم الحلقة الواحدة
    void start() => context.push('/today');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Brand.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.goldSoft),
        boxShadow: [BoxShadow(color: Brand.navy.withValues(alpha: 0.06), blurRadius: 24, offset: const Offset(0, 9))],
      ),
      child: Column(children: [
        Row(children: [
          const IconTile(Icons.menu_book_rounded, gold: true, size: 46),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('خطوتك التالية', style: TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
              Text('ابدأ حلقة اليوم', style: TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: canStart
              ? FilledButton.icon(
                  onPressed: start,
                  style: FilledButton.styleFrom(backgroundColor: Brand.navy, foregroundColor: Brand.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('بدء الحلقة الآن', style: TextStyle(fontWeight: FontWeight.w700)),
                )
              : Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(circles.isEmpty ? 'لا حلقة اليوم' : 'بدء الحلقة الآن', style: const TextStyle(color: Brand.inkMuted, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    const Icon(Icons.lock_outline, color: Brand.inkMuted, size: 19),
                  ]),
                ),
        ),
        if (!canStart && circles.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('سجّل حضورك أولاً ليُفعَّل', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
          ),
        // شاشة اليوم (فيها اختيار التاريخ) متاحة دائماً: كان طريقها الوحيد «بدء الحلقة» المقفل إن لم تنعقد الحلقة اليوم
        // أو لم يُقرّ المعلم، فلا يرصد معلم الحلقة الواحدة يوماً سابقاً (من له حلقات كثيرة تنعقد إحداها غالباً)
        if (day['locked'] != true)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: start,
              style: TextButton.styleFrom(foregroundColor: Brand.goldText),
              icon: const Icon(Icons.event_outlined, size: 18),
              label: const Text('اختيار يوم آخر', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
      ]),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats(this.h);
  final Map<String, dynamic> h;

  @override
  Widget build(BuildContext context) {
    final home = h['home'] as Map<String, dynamic>;
    Widget card(IconData icon, String value, String label, String? note, {bool gold = false}) => Expanded(
          child: SoftCard(
            onTap: () => context.go('/students'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              IconTile(icon, gold: gold),
              const SizedBox(height: 12),
              Text(value, style: const TextStyle(color: Brand.navy, fontSize: 25, fontWeight: FontWeight.w800)),
              Text(label, style: const TextStyle(color: Brand.ink, fontSize: 13, fontWeight: FontWeight.w700)),
              if (note != null) Text(note, style: const TextStyle(color: Brand.inkMuted, fontSize: 11)),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _Heading(kicker: 'نظرة سريعة', title: 'أداء الحلقة'),
      Row(children: [
        card(Icons.people_outline, '${home['enrolled'] ?? 0}', 'الطلاب المسجلون', null),
        const SizedBox(width: 11),
        card(Icons.star_outline_rounded, '${h['active_month'] ?? 0}', 'الطلاب النشطون', 'خلال هذا الشهر', gold: true),
      ]),
    ]);
  }
}

/// «نسبة إنجازي» هذا الشهر (D153): مجموع ما أُنجز من خطط طلابه على مجموعها
class _MyProgress extends StatelessWidget {
  const _MyProgress(this.h);
  final Map<String, dynamic> h;

  @override
  Widget build(BuildContext context) {
    final plan = h['plan'] as Map<String, dynamic>? ?? const {};
    final done = (plan['done'] as num?) ?? 0;
    final target = (plan['target'] as num?) ?? 0;
    final pct = target > 0 ? (done / target * 100).round() : null;
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconTile(Icons.bar_chart_rounded, gold: true),
          const SizedBox(width: 11),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('إنجاز هذا الشهر', style: TextStyle(color: Brand.goldText, fontSize: 11, fontWeight: FontWeight.w700)),
              Text('نسبة إنجازي', style: TextStyle(color: Brand.navy, fontSize: 15, fontWeight: FontWeight.w800)),
            ]),
          ),
          Text(pct == null ? '—' : '$pct%', style: const TextStyle(color: Brand.navy, fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 15),
        GoldTrack(pct == null ? 0 : pct / 100),
        const SizedBox(height: 15),
        if (target > 0)
          Row(children: [
            Expanded(child: _InfoBox(label: 'المنجز', value: '${pagesOf(done)} صفحة')),
            const SizedBox(width: 8),
            Expanded(child: _InfoBox(label: 'خطة الشهر', value: '${pagesOf(target)} صفحة')),
          ])
        else
          const Text('لا خطة مسجَّلة لهذا الشهر', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
      ]),
    );
  }
}

/// «إنجازي هذا اليوم» وزر واتساب لكل حلقة برسالة «الإنجاز اليومي» (D153، spec/64 §3)
class _Today extends StatelessWidget {
  const _Today(this.h, {required this.teacher, required this.teacherGender});
  final Map<String, dynamic> h;
  final String teacher;
  final String? teacherGender;

  @override
  Widget build(BuildContext context) {
    final home = h['home'] as Map<String, dynamic>;
    final date = home['date'] as String;
    final summaries = (h['summaries'] as List? ?? const []).cast<Map<String, dynamic>>();
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _Heading(kicker: 'أداء الحلقة', title: 'إنجازي هذا اليوم'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.2,
          children: [
            _Figure('${home['enrolled'] ?? 0}', 'المسجلون'),
            _Figure('${home['active_today'] ?? 0}', 'النشطون'),
            _Figure(pagesOf((home['new_quarters'] as num?) ?? 0), 'صفحات الحفظ'),
            _Figure(pagesOf((home['review_quarters'] as num?) ?? 0), 'صفحات المراجعة'),
          ],
        ),
        if (summaries.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final s in summaries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _WhatsAppButton(
                label: summaries.length > 1 ? 'أرسل من واتسابك: ${s['circle']}' : 'أرسل من واتسابك إلى جروب المركز',
                text: dailySummaryText(DailySummary.fromJson(s, date: date, teacher: teacher, teacherGender: teacherGender)),
              ),
            ),
        ],
      ]),
    );
  }
}

class _WhatsAppButton extends StatelessWidget {
  const _WhatsAppButton({required this.label, required this.text});
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () async {
            // يفتح واتساب برسالة جاهزة، ويختار المعلم جروب المركز ويرسل (spec/57 س2-أ)
            final ok = await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
            if (!ok && context.mounted) showToast(context, 'تعذّر فتح واتساب', error: true);
          },
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            foregroundColor: StatusColors.ok.fg,
            backgroundColor: StatusColors.ok.bg,
            side: BorderSide(color: StatusColors.ok.bd),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const WhatsAppSendIcon(),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      );
}

/// أيقونة «يُرسل من واتساب المعلم» (طلب المالك 2026-12-08): فقاعة محادثة بسماعة هاتف كشعار واتساب،
/// وعلامة إرسال في زاويتها. من أيقونات Material وبلون الزر نفسه (لا ألوان جديدة).
class WhatsAppSendIcon extends StatelessWidget {
  const WhatsAppSendIcon({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return SizedBox(
      width: size + 4,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Icon(Icons.chat_bubble_outline, size: size, color: color),
        Positioned.fill(
          child: Align(alignment: const Alignment(0, -0.15), child: Icon(Icons.phone, size: size * 0.45, color: color)),
        ),
        PositionedDirectional(
          end: -2,
          bottom: -3,
          child: Icon(Icons.send, size: size * 0.48, color: color),
        ),
      ]),
    );
  }
}

/// «بحاجة إلى انتباهك»: من تحتاج خطتهم مراجعة (D147)
class _Attention extends StatelessWidget {
  const _Attention(this.h);
  final Map<String, dynamic> h;

  @override
  Widget build(BuildContext context) {
    final review = (h['review'] as List? ?? const []).cast<Map<String, dynamic>>();
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Heading(
          kicker: 'بحاجة إلى انتباهك',
          title: 'متابعة الطلاب',
          action: review.length > 3 ? ('عرض الكل', () => context.go('/students?filter=review')) : null,
        ),
        if (review.isEmpty)
          Container(
            height: 70,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(13), border: Border.all(color: Brand.line)),
            child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.check, color: Brand.goldText, size: 17),
              SizedBox(width: 6),
              Text('لا شيء ينتظرك الآن', style: TextStyle(color: Brand.inkMuted, fontWeight: FontWeight.w500)),
            ]),
          )
        else
          for (final s in review.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => context.push('/student/${s['student_id']}', extra: <String, String?>{'name': s['name'] as String?}),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(14), border: Border.all(color: Brand.line)),
                  child: Row(children: [
                    StudentAvatar(s['name'] as String? ?? ''),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s['name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontSize: 14, fontWeight: FontWeight.w700)),
                        const Text('خطته تحتاج إلى مراجعة', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
                      ]),
                    ),
                    const Text('مراجعة الآن', style: TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
      ]),
    );
  }
}

/// حرف الطالب في مربع ذهبي (student-avatar في التصميم)
class StudentAvatar extends StatelessWidget {
  const StudentAvatar(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) => Container(
        width: 42,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(gradient: Brand.goldGradient, borderRadius: BorderRadius.circular(13)),
        child: Text(name.trim().isEmpty ? '' : name.trim().characters.first,
            style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 17)),
      );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.kicker, required this.title, this.action});
  final String kicker;
  final String title;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(3, 0, 3, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(kicker, style: const TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
              Text(title, style: const TextStyle(color: Brand.navy, fontSize: 19, fontWeight: FontWeight.w800)),
            ]),
          ),
          if (action != null)
            TextButton(
              onPressed: action!.$2,
              child: Text(action!.$1, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
            ),
        ]),
      );
}

class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(13), border: Border.all(color: Brand.line)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(value, style: const TextStyle(color: Brand.navy, fontSize: 22, fontWeight: FontWeight.w800)),
          Text(label, style: const TextStyle(color: Brand.inkMuted, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(11)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Brand.inkMuted, fontSize: 11)),
          const SizedBox(height: 3),
          Text(value, style: const TextStyle(color: Brand.navy, fontSize: 13, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _Strip extends StatelessWidget {
  const _Strip({required this.icon, required this.text});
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
