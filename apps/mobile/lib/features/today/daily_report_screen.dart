import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/daily_report.dart';
import '../../core/files.dart';
import '../../core/providers.dart';
import '../../core/quran.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// صورة «تقرير الحلقة اليومي» (D180، spec/74): معاينة ثم مشاركة بنافذة النظام (واتساب) أو حفظ.
/// تُرسم من بيانات «الحلقة اليوم» المحلية، فتعمل دون اتصال وتشمل ما سُجّل ولم يُرسل بعد.
class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key, required this.circleId});
  final String circleId;

  @override
  ConsumerState<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  final _key = GlobalKey();
  bool _busy = false;

  Future<Uint8List?> _png() async {
    final boundary = _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 1440 / ReportCard.width);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Future<void> _run(bool share, String circle, String date) async {
    setState(() => _busy = true);
    try {
      final bytes = await _png();
      if (bytes == null) throw StateError('png');
      final name = 'تقرير-$circle-$date.png';
      if (share) {
        await shareFile(bytes, name, mime: 'image/png', title: 'تقرير الحلقة اليومي', text: reportCaption(circle, date));
      } else {
        final saved = await downloadFile(bytes, name);
        if (saved != null && mounted) showToast(context, 'حُفظت الصورة');
      }
    } catch (_) {
      if (mounted) showToast(context, 'تعذّر إنشاء الصورة', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(circleDayProvider(widget.circleId));
    final profile = (ref.watch(meProvider).value?['profile'] as Map?) ?? const {};
    final homeCircles = (((ref.watch(appHomeProvider).value?['home'] as Map?)?['circles'] as List?) ?? const []).cast<Map>();
    final center = (homeCircles.where((c) => c['id'] == widget.circleId).firstOrNull ?? homeCircles.firstOrNull)?['center'] as String? ?? '';

    return Scaffold(
      backgroundColor: Brand.paper,
      body: Column(children: [
        AppHeader(title: 'تقرير الحلقة اليومي', onBack: () => Navigator.maybePop(context)),
        Expanded(
          child: day.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(circleDayProvider(widget.circleId))),
            data: (d) {
              final students = ((d['students'] as List?) ?? const []).cast<Map>();
              if (students.isEmpty) return const AsyncBody.empty('لا طلاب في الحلقة في هذا اليوم');
              final circle = (d['circle'] as Map?) ?? const {};
              final card = ReportCard(
                circle: circle['name'] as String? ?? '',
                center: center,
                teacher: profile['full_name'] as String? ?? '',
                date: d['date'] as String,
                course: circle['type'] == 'course',
                rows: reportRows(Quran.instance, students),
                paused: students.where((s) => s['attendance_state'] == 'paused').length,
                lapsed: students.where((s) => s['attendance_state'] == 'lapsed').length,
              );
              return ListView(padding: const EdgeInsets.all(12), children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('معاينة الصورة قبل إرسالها. «مشاركة» تفتح واتساب أو أي تطبيق تختاره.',
                      style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
                ),
                FittedBox(fit: BoxFit.fitWidth, child: RepaintBoundary(key: _key, child: card)),
              ]);
            },
          ),
        ),
      ]),
      bottomNavigationBar: day.value == null || ((day.value!['students'] as List?) ?? const []).isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  Expanded(
                    flex: 3,
                    child: PrimaryButton(
                      label: 'مشاركة (واتساب)',
                      icon: Icons.share,
                      busy: _busy,
                      onPressed: () => _run(true, (day.value!['circle'] as Map)['name'] as String? ?? '', day.value!['date'] as String),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: OutlineBtn(
                      label: 'حفظ الصورة',
                      icon: Icons.download,
                      onPressed: _busy ? null : () => _run(false, (day.value!['circle'] as Map)['name'] as String? ?? '', day.value!['date'] as String),
                    ),
                  ),
                ]),
              ),
            ),
    );
  }
}

/// بطاقة التقرير بعرض ثابت (720، تُلتقط بدقة 2× = 1440؛ عريضة ليتسع اسم الطالب الأول والأخير في سطر)، كصورة الويب: رأس كحلي بالشعار، والحقول، والجدول بالهوية.
class ReportCard extends StatelessWidget {
  const ReportCard({super.key, required this.circle, required this.center, required this.teacher, required this.date, required this.course, required this.rows, this.paused = 0, this.lapsed = 0});
  static const double width = 720;
  final String circle;
  final String center;
  final String teacher;
  final String date;
  final bool course;
  final List<ReportRow> rows;
  final int paused;
  final int lapsed;

  @override
  Widget build(BuildContext context) {
    final d = reportDate(date);
    final head = course ? ['اسم الطالب', 'الحضور', 'ملاحظات المحفظ'] : ['اسم الطالب', 'الحفظ المنجز', 'المراجعة', 'الواجب الجديد', 'ملاحظات المحفظ'];
    final flex = course ? const <double>[38, 16, 46] : const <double>[23, 19, 18, 19, 21];
    List<String> cells(ReportRow r) => course ? [r.name, r.attendance, r.notes] : [r.name, r.memorized, r.review, r.assignment, r.notes];
    Widget cell(String t, {bool bold = false, Color color = Brand.ink}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          // «من 24» و«إلى 39» كلمة واحدة: لا يسقط الرقم وحده إلى سطر (كالويب)
          child: Text(t.replaceAllMapped(RegExp(r'(من|إلى|صفحة) (\d+)'), (m) => '${m[1]} ${m[2]}'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.45, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: color)),
        );
    Widget field(String label, String value) => Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$label: ', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
              TextSpan(text: value.isEmpty ? '—' : value, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
            ]),
            style: const TextStyle(fontSize: 14),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: width,
        color: Brand.paper,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            height: 95,
            color: Brand.navyDeep,
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Row(children: [
              Image.asset('assets/logo-224.webp', width: 65, height: 65),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Text('تقرير الحلقة اليومي', style: TextStyle(color: Brand.white, fontSize: 25, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(circle, style: const TextStyle(color: Brand.goldLight, fontSize: 14, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              const SizedBox(width: 65),
            ]),
          ),
          Container(height: 3, decoration: const BoxDecoration(gradient: Brand.goldGradient)),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
            child: Column(children: [
              Row(children: [field('اسم المركز', center), const SizedBox(width: 8), field('اسم المحفظ', teacher)]),
              const SizedBox(height: 14),
              Row(children: [field('اليوم', d.weekday), const SizedBox(width: 8), field('التاريخ', d.date)]),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Table(
              border: TableBorder.all(color: Brand.navy, width: 0.6),
              columnWidths: {for (var i = 0; i < flex.length; i++) i: FlexColumnWidth(flex[i])},
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(decoration: const BoxDecoration(color: Brand.gold), children: [for (final h in head) cell(h, bold: true, color: Brand.navyDeep)]),
                for (var i = 0; i < rows.length; i++)
                  TableRow(
                    decoration: BoxDecoration(color: i.isOdd ? Brand.navyLight : Brand.white),
                    children: [
                      for (final (j, t) in cells(rows[i]).indexed)
                        // «لم يحفظ / لم يراجع» بالأحمر (D185)
                        !course && ((j == 1 && rows[i].missedNew) || (j == 2 && rows[i].missedReview))
                            ? cell(t, bold: true, color: StatusColors.bad.fg)
                            : cell(t, color: rows[i].missing ? Brand.inkMuted : Brand.ink),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
            child: Row(children: [
              Text('عدد الطلاب: ${rows.length}${paused + lapsed > 0 ? ' · متوقفون $paused (◔ إجازة ◑ متقطّع) · منقطعون $lapsed (○)' : ''}',
                  style: const TextStyle(color: Brand.inkMuted, fontSize: 11)),
              const Spacer(),
              const Text('أكاديمية سفراء القرآن · sufaraaalquran.com', style: TextStyle(color: Brand.inkMuted, fontSize: 11)),
            ]),
          ),
        ]),
      ),
    );
  }
}
