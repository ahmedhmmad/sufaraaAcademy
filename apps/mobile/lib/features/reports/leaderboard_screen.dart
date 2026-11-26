import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/files.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// الإحصائيات «لوحة الأوائل» كالويب (D163): بمفتاح نصي «من|إلى|البرنامج|الحلقة» (لا خريطة، تفادي إعادة الجلب)
final leaderboardProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, key) {
  final [from, to, program, circle] = key.split('|');
  return ref.watch(apiProvider).leaderboard(from, to, program: program.isEmpty ? null : program, circle: circle.isEmpty ? null : circle);
});
final hifzProgramsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).hifzPrograms());

class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});
  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String _program = '';
  String _circle = '';
  bool _busy = false;

  static const _months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  static String _d(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String get _from => _d(_month);
  String get _to {
    final end = DateTime(_month.year, _month.month + 1, 0);
    final now = DateTime.now();
    return _d(end.isAfter(now) ? DateTime(now.year, now.month, now.day) : end);
  }

  Map<String, String> get _params => {'from': _from, 'to': _to, if (_program.isNotEmpty) 'program': _program, if (_circle.isNotEmpty) 'circle': _circle};

  Future<void> _file({required bool pdf, bool save = true}) async {
    setState(() => _busy = true);
    try {
      final bytes = await ref.read(apiProvider).reportFile('leaderboard', _params, pdf: pdf);
      final name = 'الإحصائيات-${_from.substring(0, 7)}.${pdf ? 'pdf' : 'xlsx'}';
      if (save) {
        final path = await downloadFile(bytes, name);
        if (path != null && mounted) showToast(context, 'حُفظ الملف');
      } else {
        await shareFile(bytes, name,
            mime: pdf ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', title: 'الإحصائيات');
      }
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _num(num n) {
    final r = (n * 100).round() / 100;
    return r == r.roundToDouble() ? '${r.toInt()}' : '$r';
  }

  /// [off]: البرامج المعطَّلة في كل مقارنة من الخادم (D185 (9))؛ لا تدخل تلك المقارنة
  Widget _top(String title, List<Map<String, dynamic>> rows, String field, String unit, Map? off) {
    num v(Map r) => (r[field] as num?) ?? 0;
    final blocked = ((off?[field] as List?) ?? const []).map((e) => '$e').toSet();
    final sorted = [...rows.where((r) => r['program'] == null || !blocked.contains(r['program']))]..sort((a, b) => v(b).compareTo(v(a)));
    final list = sorted.where((r) => v(r) > 0).take(5).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Brand.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(color: Brand.navy, fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (list.isEmpty) const Text('لا بيانات في هذه الفترة.', style: TextStyle(color: Brand.inkMuted)),
        for (var i = 0; i < list.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${i + 1}. ${list[i]['name']} ', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                  TextSpan(text: '${list[i]['center'] ?? ''}', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
                ])),
              ),
              Text('${_num(v(list[i]))} $unit', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = _month.year == now.year && _month.month == now.month;
    final programs = ref.watch(hifzProgramsProvider).value ?? const [];
    final data0 = ref.watch(leaderboardProvider('$_from|$_to|$_program|$_circle'));
    final data = data0;
    // D165: حلقات المعلم من الخادم؛ لكل حلقة لوحة
    final circles = ((data.value?['circles'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final shownCircle = data.value?['circle'] as String?;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: const Text('الإحصائيات', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 28), children: [
        Row(children: [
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
        if (circles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DropdownButtonFormField<String>(
              key: ValueKey('circle-$shownCircle'),
              initialValue: shownCircle,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'الحلقة'),
              items: [for (final c in circles) DropdownMenuItem(value: c['id'] as String, child: Text('${c['name']}'))],
              onChanged: (v) => setState(() => _circle = v ?? ''),
            ),
          ),
        DropdownButtonFormField<String>(
          initialValue: _program,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'البرنامج'),
          items: [
            const DropdownMenuItem(value: '', child: Text('كل البرامج')),
            for (final p in programs) DropdownMenuItem(value: p['code'] as String, child: Text('${p['name']}')),
          ],
          onChanged: (v) => setState(() => _program = v ?? ''),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlineBtn(label: 'تنزيل PDF', icon: Icons.download_outlined, onPressed: _busy ? null : () => _file(pdf: true))),
          const SizedBox(width: 8),
          Expanded(child: OutlineBtn(label: 'تنزيل Excel', icon: Icons.table_view_outlined, onPressed: _busy ? null : () => _file(pdf: false))),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: OutlineBtn(label: 'إرسال PDF', icon: Icons.share_outlined, onPressed: _busy ? null : () => _file(pdf: true, save: false))),
          const SizedBox(width: 8),
          Expanded(child: OutlineBtn(label: 'إرسال Excel', icon: Icons.share_outlined, onPressed: _busy ? null : () => _file(pdf: false, save: false))),
        ]),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(color: Brand.gold)),
        const SizedBox(height: 12),
        data.when(
          loading: () => const SizedBox(height: 160, child: AsyncBody.loading()),
          error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(leaderboardProvider)),
          data: (d) {
            final rows = ((d['rows'] as List?) ?? const []).cast<Map<String, dynamic>>();
            final off = d['programs_off'] as Map?;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _top('الأكثر اجتهاداً', rows, 'score', 'نقطة', off),
              _top('الأكثر تسميعاً', rows, 'sessions', 'تسميعة', off),
              _top('الأكثر حفظاً', rows, 'new_pages', 'صفحة', off),
              _top('الأكثر مراجعة', rows, 'review_pages', 'صفحة', off),
              _top('الأكثر قراءة عربية', rows, 'reading_pages', 'صفحة', off),
              _top('الأكثر تثبيتاً', rows, 'tathbeet_pages', 'صفحة', off),
            ]);
          },
        ),
      ]),
    );
  }
}
