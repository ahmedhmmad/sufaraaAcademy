import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/files.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// كشف جدولي من الخادم (D137، D153؛ في التطبيق D158 م-د): «سجل حضوري» و«حضور الطلاب» بالجدول نفسه الذي يصدّره الويب،
/// وتنزيله PDF على ورق الأكاديمية بالعرض أو Excel ومشاركته. الشهر بالأسهم، ولحضور الطلاب اختيار الحلقة.
/// المفتاح نص «key?query» لا سجلّ فيه Map: الخريطة تُقارن بهويتها، فيتغيّر المفتاح مع كل بناء ويُعاد الطلب بلا نهاية
final reportTableProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, keyQuery) {
  final u = Uri.parse(keyQuery);
  return ref.watch(apiProvider).reportTable(u.path, u.queryParameters);
});

final myCirclesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(
  (ref) async => ((await ref.watch(apiProvider).formOptions())['circles'] as List).cast<Map<String, dynamic>>(),
);

class ReportTableScreen extends ConsumerStatefulWidget {
  const ReportTableScreen({super.key, required this.reportKey, required this.title});
  final String reportKey;
  final String title;

  @override
  ConsumerState<ReportTableScreen> createState() => _ReportTableScreenState();
}

class _ReportTableScreenState extends ConsumerState<ReportTableScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _circle;
  bool _busy = false;

  bool get _needsCircle => widget.reportKey == 'student-attendance' || _isRoster;
  /// كشف بيانات الطلاب (D194): بلا شهر، بحلقة واحدة
  bool get _isRoster => widget.reportKey == 'students-roster';
  String get _m => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';
  Map<String, String> get _params => {'circle': ?_circle, 'm': _m};

  /// تنزيل الكشف إلى الجهاز (نافذة الحفظ) أو إرساله (D161 ب-9)
  Future<void> _download({required bool pdf, bool save = true}) async {
    setState(() => _busy = true);
    try {
      final bytes = await ref.read(apiProvider).reportFile(widget.reportKey, _params, pdf: pdf);
      final name = '${widget.reportKey}-$_m.${pdf ? 'pdf' : 'xlsx'}';
      if (save) {
        final path = await downloadFile(bytes, name);
        if (path != null && mounted) showToast(context, 'حُفظ الملف');
      } else {
        await shareFile(bytes, name, mime: pdf ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', title: widget.title);
      }
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

  @override
  Widget build(BuildContext context) {
    final circles = _needsCircle ? ref.watch(myCirclesProvider) : null;
    if (_needsCircle && _circle == null && (circles?.value?.isNotEmpty ?? false)) {
      _circle = circles!.value!.first['id'] as String;
    }
    final ready = !_needsCircle || _circle != null;
    final data = ready ? ref.watch(reportTableProvider(Uri(path: widget.reportKey, queryParameters: _params).toString())) : null;
    final now = DateTime.now();
    final isCurrent = _month.year == now.year && _month.month == now.month;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: Text(widget.title, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 28), children: [
        if (!_isRoster) Row(children: [
          IconButton(
            tooltip: 'الشهر السابق',
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            icon: const Icon(Icons.chevron_right, color: Brand.navy),
          ),
          Expanded(
            child: Text('${_months[_month.month - 1]} ${_month.year}',
                textAlign: TextAlign.center, style: const TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          IconButton(
            tooltip: 'الشهر التالي',
            onPressed: isCurrent ? null : () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
            icon: Icon(Icons.chevron_left, color: isCurrent ? Brand.line : Brand.navy),
          ),
        ]),
        if (_needsCircle && (circles?.value?.length ?? 0) > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DropdownButtonFormField<String>(
              initialValue: _circle,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'الحلقة'),
              items: [for (final c in circles!.value!) DropdownMenuItem(value: c['id'] as String, child: Text('${c['name']}'))],
              onChanged: (v) => setState(() => _circle = v),
            ),
          ),
        Row(children: [
          Expanded(child: OutlineBtn(label: 'تنزيل PDF', icon: Icons.download_outlined, onPressed: _busy || !ready ? null : () => _download(pdf: true))),
          const SizedBox(width: 8),
          Expanded(child: OutlineBtn(label: 'تنزيل Excel', icon: Icons.table_view_outlined, onPressed: _busy || !ready ? null : () => _download(pdf: false))),
        ]),
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _busy || !ready ? null : () => _download(pdf: true, save: false),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: const Text('إرسال PDF'),
          ),
        ),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(color: Brand.gold)),
        const SizedBox(height: 12),
        if (circles?.hasError ?? false)
          AsyncBody.error(circles!.error!, onRetry: () => ref.invalidate(myCirclesProvider))
        else if (!ready)
          const SizedBox(height: 160, child: AsyncBody.loading())
        else
          data!.when(
            loading: () => const SizedBox(height: 200, child: AsyncBody.loading()),
            error: (e, _) => SizedBox(height: 260, child: AsyncBody.error(e, onRetry: () => ref.invalidate(reportTableProvider))),
            data: (r) => ReportView(report: r),
          ),
      ]),
    );
  }
}

/// الجدول كما في PDF: رأس ذهبي بنص كحلي، وصفوف متناوبة بالكحلي الفاتح، وحدود كحلية، والجمعة مظللة (D153)
class ReportView extends StatelessWidget {
  const ReportView({super.key, required this.report});
  final Map<String, dynamic> report;

  @override
  Widget build(BuildContext context) {
    final meta = (report['meta'] as List? ?? const []).map((m) => (m as List).map((x) => '$x').toList()).toList();
    final sections = (report['sections'] as List? ?? const []).cast<Map<String, dynamic>>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${report['title'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: Brand.navy, fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Wrap(alignment: WrapAlignment.center, spacing: 14, runSpacing: 4, children: [
        for (final m in meta)
          Text.rich(TextSpan(children: [
            TextSpan(text: '${m[0]} : ', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
            TextSpan(text: m.length > 1 ? m[1] : '', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
          ])),
      ]),
      if (report['note'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${report['note']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 12))),
      const SizedBox(height: 10),
      for (final s in sections) ...[
        if (s['heading'] != null)
          Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text('${s['heading']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800))),
        _Section(s),
        const SizedBox(height: 10),
      ],
    ]);
  }
}

class _Section extends StatelessWidget {
  const _Section(this.s);
  final Map<String, dynamic> s;

  @override
  Widget build(BuildContext context) {
    final headers = (s['headers'] as List).map((h) => '$h').toList();
    final rows = (s['rows'] as List? ?? const []).map((r) => (r as List).map((c) => c == null ? '' : '$c').toList()).toList();
    final fridays = {...(s['fridays'] as List? ?? const []).map((x) => (x as num).toInt())};
    final total = s['total'] as Map<String, dynamic>?;
    if (rows.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
        child: Text('${s['empty'] ?? 'لا بيانات'}', textAlign: TextAlign.center, style: const TextStyle(color: Brand.inkMuted)),
      );
    }
    Widget cell(String text, {bool head = false, Color? bg, bool bold = false}) => Container(
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          alignment: Alignment.center,
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: Brand.navy, fontSize: head ? 11 : 12, fontWeight: head || bold ? FontWeight.w800 : FontWeight.w500, height: 1.25)),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        // الخلية تملأ ارتفاع صفها فلا فراغ أبيض فوق الرؤوس القصيرة
        defaultVerticalAlignment: TableCellVerticalAlignment.fill,
        border: TableBorder.all(color: Brand.navy, width: 0.6),
        children: [
          TableRow(children: [
            for (var c = 0; c < headers.length; c++) cell(headers[c], head: true, bg: fridays.contains(c) ? Brand.goldLight : Brand.gold),
          ]),
          for (var i = 0; i < rows.length; i++)
            TableRow(children: [
              for (var c = 0; c < headers.length; c++)
                cell(c < rows[i].length ? rows[i][c] : '', bg: fridays.contains(c) ? Brand.goldSoft : (i.isOdd ? Brand.navyLight : Brand.white)),
            ]),
          if (total != null)
            TableRow(children: [
              for (var c = 0; c < headers.length; c++)
                c == 0
                    ? cell('${total['label']}', bold: true, bg: Brand.goldSoft)
                    : c < ((total['span'] as num?)?.toInt() ?? 1)
                        ? cell('', bg: Brand.goldSoft)
                        : cell(_totalAt(total, c), bold: true, bg: Brand.goldSoft),
            ]),
        ],
      ),
    );
  }

  static String _totalAt(Map<String, dynamic> t, int c) {
    final values = (t['values'] as List? ?? const []);
    final i = c - ((t['span'] as num?)?.toInt() ?? 1);
    return i >= 0 && i < values.length && values[i] != null ? '${values[i]}' : '';
  }
}
