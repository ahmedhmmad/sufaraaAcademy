import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/files.dart';
import '../../core/providers.dart';
import '../../core/quran.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/pdf_preview.dart';

/// حال التقرير كما يراها المعلم (spec/141): «ينتظر الاعتماد» مسودة أُرسلت
({String label, Color bg, Color fg}) reportState(Map<String, dynamic> r) {
  if (r['status'] == 'approved') return (label: 'معتمد', bg: StatusColors.ok.bg, fg: StatusColors.ok.fg);
  if (r['submitted_at'] != null) return (label: 'ينتظر الاعتماد', bg: StatusColors.info.bg, fg: StatusColors.info.fg);
  if (r['returned'] == true || r['return_reason'] != null || r['reopen_reason'] != null) {
    return (label: 'أُعيد إليك', bg: StatusColors.bad.bg, fg: StatusColors.bad.fg);
  }
  return (label: 'لم يُرسل', bg: Brand.goldSoft, fg: Brand.goldText);
}

/// تقارير حلقاتي، الأحدث شهراً أولاً. لا تبقى محفوظة بعد الخروج من الشاشة: قد يعيدها المشرف أو يعتمدها
final monthlyReportsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final list = (await ref.watch(apiProvider).monthlyReports()).cast<Map<String, dynamic>>();
  list.sort((a, b) => '${b['period']}'.compareTo('${a['period']}'));
  return list;
});

final monthlyReportProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, id) => ref.watch(apiProvider).monthlyReport(id),
);

/// أنشطة الشهر وإمكانية التصدير (D162)، بمفتاح نصي «الحلقة|الشهر» لا خريطة (تفادي إعادة الجلب)
final monthlyExtrasProvider = FutureProvider.autoDispose.family<({List<Map<String, dynamic>> acts, bool canExport}), String>((ref, key) async {
  final api = ref.watch(apiProvider);
  final [circle, period] = key.split('|');
  final res = await Future.wait([api.circleMonthActivities(circle, period), api.canExportCircle(circle)]);
  return (acts: (res[0] as List).cast<Map<String, dynamic>>(), canExport: res[1] as bool);
});

/// «التقرير الشهري» (البرومبت 2-د، D108): الأنشطة والإنجازات، وعدد اللقاءات بمقترح من الحضور، وملاحظة كل طالب.
/// المسودة تُعدَّل، والمعتمد للقراءة فقط (الخادم يرفض التعديل بعد الاعتماد).
class MonthlyReportScreen extends ConsumerStatefulWidget {
  const MonthlyReportScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<MonthlyReportScreen> createState() => _MonthlyReportScreenState();
}

class _MonthlyReportScreenState extends ConsumerState<MonthlyReportScreen> {
  final _lessons = TextEditingController();
  final _meetings = TextEditingController();
  String? _loadedFor;
  bool _saving = false;
  bool _rebuilding = false;

  @override
  void dispose() {
    _lessons.dispose();
    _meetings.dispose();
    super.dispose();
  }

  void _fill(Map<String, dynamic> d) {
    final r = d['report'] as Map<String, dynamic>;
    final key = '${r['id']}:${r['version']}';
    if (_loadedFor == key) return;
    _loadedFor = key;
    _lessons.text = r['lessons_done'] as String? ?? '';
    _meetings.text = r['meetings_count'] == null ? '' : '${r['meetings_count']}';
  }

  Future<void> _saveSummary(Map<String, dynamic> report) async {
    final meetings = _meetings.text.trim().isEmpty ? null : int.tryParse(_meetings.text.trim());
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).setMonthlyReportSummary(
            widget.id,
            lessons: _lessons.text,
            meetings: meetings,
            expectedVersion: (report['version'] as num?)?.toInt(),
          );
      _loadedFor = null;
      ref.invalidate(monthlyReportProvider(widget.id));
      if (mounted) showToast(context, 'حُفظ ملخص الشهر');
    } catch (e) {
      final err = ApiError.from(e);
      if (err.code == 'stale_version') {
        _loadedFor = null;
        ref.invalidate(monthlyReportProvider(widget.id));
      }
      if (mounted) showToast(context, err.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _rebuild(Map<String, dynamic> d) async {
    setState(() => _rebuilding = true);
    try {
      final r = d['report'] as Map<String, dynamic>;
      await ref.read(apiProvider).buildMonthlyReport((d['circle'] as Map)['id'] as String, parseDate(r['period'])!);
      ref.invalidate(monthlyReportProvider(widget.id));
      ref.invalidate(monthlyReportsProvider);
      if (mounted) showToast(context, 'حُدّثت أرقام الشهر من الأعمال والحضور');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _rebuilding = false);
    }
  }

  bool _submitting = false;

  Future<void> _submit(Map<String, dynamic> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إرسال التقرير للاعتماد'),
        content: const Text('تُحدَّث الأرقام من السجلات ويصل التقرير إلى من يعتمده. ولا تعدّله بعدها إلا إن أُعيد إليك.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إرسال')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // من الحاوية لا من الشاشة: قد يرجع المعلم إلى القائمة قبل وصول الرد
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _submitting = true);
    try {
      await ref.read(apiProvider).submitMonthlyReport(widget.id, (r['version'] as num).toInt());
      if (mounted) showToast(context, 'أُرسل التقرير للاعتماد');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      _loadedFor = null;
      container.invalidate(monthlyReportProvider(widget.id));
      container.invalidate(monthlyReportsProvider);
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// ملخص كُتب ولم يُحفظ: يُحفظ أولاً، فلا يُقفل التقرير دونه
  bool _unsaved(Map<String, dynamic> r) =>
      _lessons.text.trim() != (r['lessons_done'] as String? ?? '').trim() ||
      _meetings.text.trim() != (r['meetings_count'] == null ? '' : '${r['meetings_count']}');

  bool _exporting = false;

  /// تنزيل التقرير أو إرساله PDF على ورق الأكاديمية أو Excel، كالويب (D162)
  /// [preview]: معاينة PDF داخل التطبيق بدل التنزيل ثم الفتح (D185 (5))، ومنها التنزيل والإرسال
  Future<void> _export(Map<String, dynamic> d, {required bool pdf, bool save = true, bool preview = false}) async {
    final circle = d['circle'] as Map<String, dynamic>;
    final p = parseDate((d['report'] as Map)['period'])!;
    final m = '${p.year}-${p.month.toString().padLeft(2, '0')}';
    setState(() => _exporting = true);
    try {
      final bytes = await ref.read(apiProvider).monthlyReportFile(circle['id'] as String, m, pdf: pdf);
      final name = 'التقرير الشهري - ${circle['name']} - $m.${pdf ? 'pdf' : 'xlsx'}';
      if (preview) {
        if (mounted) {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PdfPreviewScreen(bytes: bytes, name: name, title: 'التقرير الشهري')));
        }
      } else if (save) {
        final path = await downloadFile(bytes, name);
        if (path != null && mounted) showToast(context, 'حُفظ الملف');
      } else {
        await shareFile(bytes, name,
            mime: pdf ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', title: 'التقرير الشهري');
      }
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _exportBar(Map<String, dynamic> d) {
    final off = _exporting;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OutlineBtn(label: 'معاينة التقرير', icon: Icons.visibility_outlined, onPressed: off ? null : () => _export(d, pdf: true, preview: true)),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: OutlineBtn(label: 'تنزيل PDF', icon: Icons.download_outlined, onPressed: off ? null : () => _export(d, pdf: true))),
        const SizedBox(width: 8),
        Expanded(child: OutlineBtn(label: 'تنزيل Excel', icon: Icons.table_view_outlined, onPressed: off ? null : () => _export(d, pdf: false))),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: OutlineBtn(label: 'إرسال PDF', icon: Icons.share_outlined, onPressed: off ? null : () => _export(d, pdf: true, save: false))),
        const SizedBox(width: 8),
        Expanded(child: OutlineBtn(label: 'إرسال Excel', icon: Icons.share_outlined, onPressed: off ? null : () => _export(d, pdf: false, save: false))),
      ]),
      if (off) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(color: Brand.gold)),
    ]);
  }

  Widget _kpi(String label, String value, String? hint) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Brand.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(color: Brand.navy, fontSize: 18, fontWeight: FontWeight.w800)),
            if (hint != null) Text(hint, style: const TextStyle(color: Brand.inkMuted, fontSize: 11)),
          ]),
        ),
      );

  Widget _kpis(List<Map<String, dynamic>> rows) {
    num sum(String k) => rows.fold<num>(0, (s, r) => s + ((r[k] as num?) ?? 0));
    String pages(num q) => '${formatPages(q / 4)} ص';
    final withNew = rows.where((r) => ((r['new_quarters'] as num?) ?? 0) > 0).length;
    final noted = rows.where((r) => (r['teacher_notes'] as String?)?.trim().isNotEmpty ?? false).length;
    return Column(children: [
      Row(children: [
        _kpi('الطلاب', '${rows.length}', '$withNew منهم حفظوا جديداً'),
        const SizedBox(width: 8),
        _kpi('مجموع الحفظ', pages(sum('new_quarters')), null),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        _kpi('مجموع المراجعة', pages(sum('review_quarters')), null),
        const SizedBox(width: 8),
        _kpi('ملاحظات المعلم', '$noted من ${rows.length}', noted < rows.length ? 'أضف ملاحظة لكل طالب قبل الاعتماد' : 'لكل طالب ملاحظة'),
      ]),
    ]);
  }

  Widget _activity(Map<String, dynamic> a) {
    final done = a['status'] == 'done';
    final st = done ? StatusColors.ok : StatusColors.bad;
    final date = parseDate(a['date']);
    final honorees = ((a['honorees'] as List?) ?? const []).cast<Map>();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Brand.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${a['title'] ?? ''}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: st.bg, borderRadius: BorderRadius.circular(99)),
            child: Text(done ? 'منفَّذة' : 'لم تُنفَّذ', style: TextStyle(color: st.fg, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          '${a['kind_ar'] ?? ''}${date == null ? '' : ' · ${date.year}/${date.month}/${date.day}'}${done && a['attendees'] != null ? ' · الحضور ${a['attendees']}' : ''}',
          style: const TextStyle(color: Brand.inkMuted, fontSize: 13),
        ),
        if (done && (a['teacher_report'] as String?)?.isNotEmpty == true)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('${a['teacher_report']}', style: const TextStyle(color: Brand.navy))),
        if (!done && a['reason'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${a['reason']}', style: TextStyle(color: st.fg))),
        for (final h in honorees)
          Text('• ${h['name'] ?? ''}${h['reason'] != null ? ' — ${h['reason']}' : ''}', style: const TextStyle(color: Brand.ink, fontSize: 13)),
      ]),
    );
  }

  Future<void> _note(Map<String, dynamic> row) async {
    final c = TextEditingController(text: row['teacher_notes'] as String? ?? '');
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Brand.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(ctx).bottom + 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('ملاحظة: ${row['name']}', style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(controller: c, maxLines: 4, maxLength: 1000, autofocus: true),
          const SizedBox(height: 8),
          PrimaryButton(label: 'حفظ الملاحظة', onPressed: () => Navigator.pop(ctx, c.text)),
        ]),
      ),
    );
    if (saved == null) return;
    try {
      await ref.read(apiProvider).setMonthlyReportNote(widget.id, row['student_id'] as String, saved);
      ref.invalidate(monthlyReportProvider(widget.id));
      if (mounted) showToast(context, 'حُفظت الملاحظة');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(monthlyReportProvider(widget.id));
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'التقرير الشهري', onBack: () => context.pop()),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(monthlyReportProvider(widget.id))),
            data: (d) {
              _fill(d);
              return _body(d);
            },
          ),
        ),
      ]),
    );
  }

  Widget _body(Map<String, dynamic> d) {
    final r = d['report'] as Map<String, dynamic>;
    final circle = d['circle'] as Map<String, dynamic>;
    final rows = ((d['rows'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final canEdit = d['can_edit'] == true;
    final approved = r['status'] == 'approved';
    final state = reportState(r);
    final canSubmit = d['can_submit'] == true;
    final ended = d['month_ended'] == true;
    final reason = r['submitted_at'] != null || approved ? null : (r['return_reason'] ?? r['reopen_reason']) as String?;
    final suggested = (d['suggested_meetings'] as num?)?.toInt();
    final extras = ref.watch(monthlyExtrasProvider('${circle['id']}|${(r['period'] as String).substring(0, 10)}')).value;

    return RefreshIndicator(
      color: Brand.gold,
      onRefresh: () {
        _loadedFor = null;
        return ref.refresh(monthlyReportProvider(widget.id).future);
      },
      child: ListView(padding: const EdgeInsets.all(16), children: [
        CardBox(
          stripe: kindStripe(circle['type'] as String? ?? 'hifz'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(arabicMonth(parseDate(r['period'])!),
                      style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w500)),
                  Text(circle['name'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: state.bg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (approved) Icon(Icons.lock_outline, size: 14, color: StatusColors.ok.fg),
                  if (approved) const SizedBox(width: 4),
                  Text(state.label, style: TextStyle(color: state.fg, fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
              ),
            ]),
            if (reason != null) ...[
              const SizedBox(height: 8),
              Text('سبب الإعادة: $reason', style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
            ],
            if (canEdit) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _rebuilding ? null : () => _rebuild(d),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('تحديث الأرقام من الأعمال والحضور'),
                ),
              ),
            ],
          ]),
        ),
        if (extras?.canExport == true) ...[const SizedBox(height: 12), _exportBar(d)],
        const SizedBox(height: 12),
        _kpis(rows),
        const SizedBox(height: 16),
        const Text('الأنشطة والإنجازات :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(controller: _lessons, enabled: canEdit, maxLines: 4, maxLength: 1000),
        const SizedBox(height: 6),
        const Text('عدد اللقاءات :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Row(children: [
          SizedBox(
            width: 110,
            child: TextField(
              controller: _meetings,
              enabled: canEdit,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
            ),
          ),
          const SizedBox(width: 12),
          if (suggested != null)
            Expanded(
              child: Row(children: [
                Flexible(
                  child: Text('مقترح من الحضور: $suggested', style: const TextStyle(color: Brand.goldText)),
                ),
                if (canEdit)
                  TextButton(onPressed: () => _meetings.text = '$suggested', child: const Text('قبول')),
              ]),
            ),
        ]),
        if (canEdit) ...[
          const SizedBox(height: 14),
          PrimaryButton(label: 'حفظ الملخص', busy: _saving, onPressed: () => _saveSummary(r)),
        ],
        const SizedBox(height: 22),
        SectionHeading(kicker: 'الطلاب', title: 'مجاميع الشهر', trailing: CountBadge('${rows.length} طالباً')),
        const SizedBox(height: 10),
        if (rows.isEmpty) const AsyncBody.empty('لا طلاب في التقرير؛ حدّث الأرقام'),
        for (var i = 0; i < rows.length; i++) _row(rows[i], i.isOdd, canEdit),
        const SizedBox(height: 22),
        SectionHeading(kicker: 'الشهر', title: 'الأنشطة والفعاليات', trailing: CountBadge('${extras?.acts.length ?? 0}')),
        const SizedBox(height: 10),
        if (extras != null && extras.acts.isEmpty) const AsyncBody.empty('لا أنشطة مسجلة في هذا الشهر'),
        for (final a in extras?.acts ?? const <Map<String, dynamic>>[]) _activity(a),
        if (canSubmit) ...[
          const SizedBox(height: 22),
          PrimaryButton(
            label: 'إرسال للاعتماد',
            busy: _submitting,
            onPressed: !ended
                ? null
                : () => _unsaved(r) ? showToast(context, 'احفظ الملخص أولاً ثم أرسل التقرير', error: true) : _submit(r),
          ),
          if (!ended)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('يُرسل التقرير بعد نهاية الشهر', textAlign: TextAlign.center, style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ),
        ],
      ]),
    );
  }

  Widget _row(Map<String, dynamic> row, bool alt, bool canEdit) {
    String pages(Object? q) => formatPages(((q as num?) ?? 0) / 4);
    final note = (row['teacher_notes'] as String?)?.trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: alt ? Brand.navyLight : Brand.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(row['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          if (row['completed_quran'] == true)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(gradient: Brand.goldGradient, borderRadius: BorderRadius.circular(99)),
              child: const Text('خاتم', style: TextStyle(color: Brand.navy, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ]),
        const SizedBox(height: 4),
        Text('حفظ ${pages(row['new_quarters'])} ص · مراجعة ${pages(row['review_quarters'])} ص · حضور ${row['attendance_days'] ?? 0} يوماً',
            style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
        if (note != null && note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(note, style: const TextStyle(color: Brand.ink)),
        ],
        if (canEdit)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => _note(row),
              icon: const Icon(Icons.edit_note, size: 18),
              label: Text(note == null || note.isEmpty ? 'ملاحظة' : 'تعديل الملاحظة'),
            ),
          ),
      ]),
    );
  }
}
