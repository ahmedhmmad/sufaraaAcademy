import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/files.dart';
import '../../core/letters.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'archive_screen.dart' show letterKind, letterStatus;

/// الكتاب كاملاً في التطبيق (D158 م-ج): النص مرسوماً من كتله، والإقرار بالاطلاع للمستلم (spec/48)، وPDF الصادر.
/// وللمسودة: الاعتماد بالتوقيع، والتعديل والإصدار والحذف لمن يديرها؛ وللصادر: الإرسال إلى من يحق لك مخاطبته (D155).
final letterProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, id) => ref.watch(apiProvider).getLetter(id));

class LetterScreen extends ConsumerStatefulWidget {
  const LetterScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<LetterScreen> createState() => _LetterScreenState();
}

class _LetterScreenState extends ConsumerState<LetterScreen> {
  Map<String, dynamic>? _receipt;
  Timer? _ping;
  bool _reachedEnd = false;
  bool _busy = false;
  bool _started = false;

  @override
  void dispose() {
    _ping?.cancel();
    super.dispose();
  }

  /// متابعة القراءة كالويب: فتح فوري، ثم نبضة كل 5 ثوانٍ، والوصول إلى آخر النص (للمستلم فقط)
  void _track() {
    if (_started) return;
    _started = true;
    Future<void> ping(int s) async {
      try {
        final r = await ref.read(apiProvider).letterViewPing(widget.id, s, _reachedEnd);
        if (mounted && r is Map) setState(() => _receipt = r.cast<String, dynamic>());
      } catch (_) {}
    }

    ping(0);
    _ping = Timer.periodic(const Duration(seconds: 5), (_) => ping(5));
  }

  Future<void> _run(Future<void> Function() action, String ok) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(letterProvider(widget.id));
      if (mounted) showToast(context, ok);
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('تأكيد')),
          ],
        ),
      ) ==
      true;

  /// PDF الكتاب: تنزيل إلى الجهاز (نافذة الحفظ) أو إرسال (D161 ب-9)
  Future<void> _pdf(Map<String, dynamic> l, {required bool save}) => _run(() async {
        final bytes = await ref.read(apiProvider).letterPdf(widget.id);
        final name = '${(l['ref_number'] as String? ?? 'letter').replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_')}.pdf';
        if (save) {
          await downloadFile(bytes, name);
        } else {
          await shareFile(bytes, name, mime: 'application/pdf', title: l['title'] as String?);
        }
      }, save ? 'حُفظ الملف' : 'فُتح الملف');

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(letterProvider(widget.id));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: Text(letterKind[data.value?['kind']] ?? 'كتاب', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(letterProvider(widget.id))),
        data: (l) {
          if (l == null) return const AsyncBody.empty('الكتاب غير موجود أو لا يحق لك الاطلاع عليه');
          final status = l['status'] as String? ?? 'draft';
          final issued = status == 'issued';
          final recipient = l['to_me'] == true || l['my_read_at'] != null || _receipt != null;
          if (issued) WidgetsBinding.instance.addPostFrameCallback((_) => _track());
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (!_reachedEnd && n.metrics.pixels >= n.metrics.maxScrollExtent - 40) _reachedEnd = true;
              return false;
            },
            child: ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: [
              _Header(l: l),
              const SizedBox(height: 12),
              _Paper(l: l),
              const SizedBox(height: 14),
              ..._actions(l, status, issued, recipient),
            ]),
          );
        },
      ),
    );
  }

  List<Widget> _actions(Map<String, dynamic> l, String status, bool issued, bool recipient) {
    final manage = l['access'] == 'manage';
    final acked = _receipt?['acknowledged_at'] as String?;
    return [
      if (issued && _receipt != null)
        acked != null
            ? _Note('أقررتَ بالاطلاع ${acked.substring(0, 10)}', StatusColors.ok)
            : Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Brand.goldSoft, borderRadius: BorderRadius.circular(16), border: Border.all(color: Brand.gold)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('بعد قراءتك الكتاب أقرّ بالاطلاع عليه؛ يُرسل إقرارك إلى الإدارة بتوقيعك في «كشف الاطلاع».',
                      style: TextStyle(color: Brand.navy)),
                  const SizedBox(height: 10),
                  PrimaryButton(
                    label: 'أقرّ بأني اطّلعت على هذا الكتاب',
                    busy: _busy,
                    onPressed: () async {
                      if (!await _confirm('الإقرار بالاطلاع', 'أقرّ بأني اطّلعت على هذا الكتاب. يُحفظ إقراري بتوقيعي ووقته، ولا يُلغى.')) return;
                      await _run(() async {
                        final r = await ref.read(apiProvider).acknowledgeLetter(widget.id);
                        setState(() => _receipt = {...?_receipt, 'acknowledged_at': r['acknowledged_at']});
                      }, 'سُجّل إقرارك');
                    },
                  ),
                ]),
              ),
      if (l['my_signature_pending'] == true && status == 'draft') ...[
        const SizedBox(height: 10),
        PrimaryButton(
          label: 'اعتماد وتوقيع',
          icon: Icons.draw_outlined,
          busy: _busy,
          onPressed: () async {
            if (await _confirm('اعتماد بتوقيعك', 'اعتماد «${l['title']}» بتوقيعك؟')) await _run(() => ref.read(apiProvider).signLetter(widget.id), 'اعتمدت الكتاب');
          },
        ),
      ],
      if (manage && status == 'draft') ...[
        const SizedBox(height: 10),
        PrimaryButton(
          label: 'إصدار PDF مختوم',
          icon: Icons.verified_outlined,
          busy: _busy,
          onPressed: () async {
            final unsigned = (l['signers'] as List? ?? const []).any((s) => (s as Map)['signed_at'] == null);
            if (!await _confirm('إصدار الكتاب',
                'إصدار «${l['title']}» برقم وتاريخ اليوم؟ بعد الإصدار لا يُعدَّل، ويظهر توقيع من اعتمد فقط${unsigned ? ' (بعض الموقّعين لم يعتمدوا)' : ''}.')) {
              return;
            }
            await _run(() => ref.read(apiProvider).issueLetter(widget.id), 'صدر الكتاب');
          },
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlineBtn(
              label: 'تعديل',
              icon: Icons.edit_outlined,
              onPressed: _busy ? null : () async {
                await context.push('/letters/${widget.id}/edit');
                ref.invalidate(letterProvider(widget.id));
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlineBtn(
              label: 'حذف',
              icon: Icons.delete_outline,
              onPressed: _busy
                  ? null
                  : () async {
                      if (!await _confirm('حذف المسودة', 'حذف المسودة نهائياً؟')) return;
                      await _run(() => ref.read(apiProvider).deleteLetter(widget.id), 'حُذفت');
                      if (mounted) context.pop();
                    },
            ),
          ),
        ]),
      ],
      if (issued || status == 'cancelled') ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlineBtn(label: 'تنزيل PDF', icon: Icons.download_outlined, onPressed: _busy ? null : () => _pdf(l, save: true))),
          const SizedBox(width: 8),
          Expanded(child: OutlineBtn(label: 'إرسال', icon: Icons.share_outlined, onPressed: _busy ? null : () => _pdf(l, save: false))),
        ]),
      ],
      if (manage && issued) ...[
        const SizedBox(height: 10),
        PrimaryButton(
          label: 'إرسال',
          icon: Icons.send_outlined,
          onPressed: () async {
            final sent = await showModalBottomSheet<bool>(
              context: context,
              isScrollControlled: true,
              backgroundColor: Brand.white,
              builder: (_) => _SendSheet(id: widget.id),
            );
            if (sent == true) ref.invalidate(letterProvider(widget.id));
          },
        ),
      ],
      if (status == 'cancelled' && l['cancel_reason'] != null) ...[
        const SizedBox(height: 10),
        _Note('سبب الإلغاء: ${l['cancel_reason']}', StatusColors.bad),
      ],
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.l});
  final Map<String, dynamic> l;

  @override
  Widget build(BuildContext context) {
    final signers = (l['signers'] as List? ?? const []).cast<Map<String, dynamic>>();
    final status = l['status'] as String? ?? 'draft';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l['title'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontSize: 21, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 4, children: [
        Text(letterStatus[status] ?? status, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        if (l['ref_number'] != null && status != 'issuing') Text('${l['ref_number']}', textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.inkMuted)),
        if (l['creator'] != null) Text('${l['creator']}', style: const TextStyle(color: Brand.inkMuted)),
      ]),
      if (status == 'draft' && signers.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final s in signers)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: s['signed_at'] != null ? StatusColors.ok.bg : Brand.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: s['signed_at'] != null ? StatusColors.ok.bd : Brand.line),
              ),
              child: Text('${s['title']}: ${s['name']} ${s['signed_at'] != null ? '✓' : '· لم يعتمد'}',
                  style: TextStyle(color: s['signed_at'] != null ? StatusColors.ok.fg : Brand.inkMuted, fontSize: 12)),
            ),
        ]),
      ],
    ]);
  }
}

/// ورقة الكتاب: المخاطَب والتحية والنص والختام وجهة الإصدار والموقّعون (كما في الـPDF، بلا ترويسة)
class _Paper extends StatelessWidget {
  const _Paper({required this.l});
  final Map<String, dynamic> l;

  @override
  Widget build(BuildContext context) {
    final blocks = (l['body'] as List? ?? const []).cast<Map<String, dynamic>>();
    final signers = (l['signers'] as List? ?? const []).cast<Map<String, dynamic>>();
    var n = 0;
    String? s(String k) => (l[k] as String?)?.trim().isNotEmpty == true ? (l[k] as String).trim() : null;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
      decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Brand.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (s('subject') != null) ...[
          Text.rich(TextSpan(children: [
            const TextSpan(text: 'الموضوع: ', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w800)),
            TextSpan(text: s('subject'), style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
          ])),
          const SizedBox(height: 10),
        ],
        if (s('addressee') != null) Text(s('addressee')!, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
        if (s('greeting') != null) Padding(padding: const EdgeInsets.only(top: 6, bottom: 8), child: Text(s('greeting')!, style: const TextStyle(color: Brand.ink))),
        for (final b in blocks)
          Padding(
            // D202: الإزاحة والقوائم المتداخلة
            padding: EdgeInsetsDirectional.only(bottom: 8, start: 16.0 * ((b['ind'] as num?)?.toInt() ?? 0)),
            child: switch (b['t']) {
              'h' => Text.rich(text(b), textAlign: align(b, TextAlign.start),
                  style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: b['lv'] == 1 ? 21 : b['lv'] == 2 ? 18 : 16)),
              'li' => Text.rich(TextSpan(children: [TextSpan(text: '${++n}. ', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w800)), text(b)]),
                  style: TextStyle(color: Brand.ink, height: lineHeight(b))),
              'ul' => Text.rich(TextSpan(children: [const TextSpan(text: '•  ', style: TextStyle(color: Brand.gold)), text(b)]),
                  style: TextStyle(color: Brand.ink, height: lineHeight(b))),
              'tbl' => _LetterTable(rows: (b['rows'] as List).map((r) => (r as List).map((c) => '$c').toList()).toList()),
              'img' => Text('[صورة ${b['n']}: تظهر في ملف PDF]', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
              'hr' => const Divider(color: Brand.navy, thickness: 1.2),
              // فاصل الصفحة للـPDF فقط
              'pb' => const SizedBox.shrink(),
              _ => Text.rich(text(b), textAlign: align(b, TextAlign.justify), style: TextStyle(color: Brand.ink, height: lineHeight(b))),
            },
          ),
        if (s('closing') != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(s('closing')!, style: const TextStyle(color: Brand.ink, height: 1.7))),
        if (s('issuer_line') != null)
          Padding(padding: const EdgeInsets.only(top: 10), child: Text(s('issuer_line')!, textAlign: TextAlign.center, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800))),
        if (signers.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(alignment: WrapAlignment.spaceEvenly, spacing: 16, runSpacing: 10, children: [
            for (final sg in signers)
              Column(children: [
                Text('${sg['title']}', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700, fontSize: 13)),
                Text('${(sg['honorific'] as String?)?.isNotEmpty == true ? '${sg['honorific']} ' : ''}${sg['name']}',
                    style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
              ]),
          ]),
        ],
      ]),
    );
  }

  static const _colors = {'navy': Brand.navy, 'gold': Brand.goldText, 'goldBright': Brand.gold, 'ink': Brand.ink, 'muted': Brand.inkMuted};
  static const _highlights = {'goldSoft': Brand.goldSoft, 'goldLight': Brand.goldLight, 'navyLight': Brand.navyLight};

  /// D217: لون من الهوية بمفتاحه، أو أي لون #rrggbb
  static Color? colorOf(Object? v, Map<String, Color> brand) {
    if (v is! String) return null;
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(v);
    return brand[v] ?? (m == null ? null : Color(0xFF000000 | int.parse(m.group(1)!, radix: 16)));
  }

  static TextAlign align(Map<String, dynamic> b, TextAlign fallback) => switch (b['align']) {
        'center' => TextAlign.center,
        'right' => TextAlign.right,
        'left' => TextAlign.left,
        'justify' => TextAlign.justify,
        _ => fallback,
      };

  static double lineHeight(Map<String, dynamic> b) => ((b['lh'] as num?)?.toDouble() ?? 1.4) + 0.3;

  /// نص الكتلة: القطع المنسَّقة r إن وُجدت (D202: مائل وشطب وحجم ولون وتظليل؛ D217: أي لون)، وإلا x بعريضه وتسطيره
  static TextSpan text(Map<String, dynamic> b) {
    final runs = b['r'];
    if (runs is! List || runs.isEmpty) return inline('${b['x']}');
    return TextSpan(children: [
      for (final r in runs.cast<Map<String, dynamic>>())
        TextSpan(
          text: '${r['x']}',
          style: TextStyle(
            fontWeight: r['b'] == 1 ? FontWeight.w800 : null,
            fontStyle: r['i'] == 1 ? FontStyle.italic : null,
            decoration: TextDecoration.combine([
              if (r['u'] == 1) TextDecoration.underline,
              if (r['s'] == 1) TextDecoration.lineThrough,
            ]),
            // الحجم بالنقطة في الـPDF؛ هنا بنسبته إلى خط الشاشة
            fontSize: r['z'] is num ? (r['z'] as num).toDouble() * 1.15 : null,
            color: colorOf(r['c'], _colors),
            backgroundColor: colorOf(r['hl'], _highlights),
            // الخطوط المختارة (D217) في الـPDF؛ التطبيق يعرض النص بخطه
          ),
        ),
    ]);
  }

  /// **عريض** و__تسطير__ داخل السطر (letters.ts inlineHtml)، والنص يبقى نصاً
  static TextSpan inline(String x) {
    final spans = <TextSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|__(.+?)__');
    var i = 0;
    for (final m in re.allMatches(x)) {
      if (m.start > i) spans.add(TextSpan(text: x.substring(i, m.start)));
      spans.add(m.group(1) != null
          ? TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w800))
          : TextSpan(text: m.group(2), style: const TextStyle(decoration: TextDecoration.underline)));
      i = m.end;
    }
    if (i < x.length) spans.add(TextSpan(text: x.substring(i)));
    return TextSpan(children: spans);
  }
}

/// جدول الكتاب: رأس ذهبي بنص كحلي، وصفوف متناوبة، وحدود كحلية رفيعة (CLAUDE.md)
class _LetterTable extends StatelessWidget {
  const _LetterTable({required this.rows});
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final cols = rows.fold<int>(0, (n, r) => r.length > n ? r.length : n);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: Brand.navy, width: 0.6),
        children: [
          for (var i = 0; i < rows.length; i++)
            TableRow(
              decoration: BoxDecoration(color: i == 0 ? Brand.gold : (i.isEven ? Brand.navyLight : Brand.white)),
              children: [
                for (var c = 0; c < cols; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Text(c < rows[i].length ? rows[i][c] : '',
                        textAlign: TextAlign.center, style: TextStyle(color: Brand.navy, fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w500)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, this.tone);
  final String text;
  final StatusColor tone;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: tone.bd)),
        child: Text(text, style: TextStyle(color: tone.fg, fontWeight: FontWeight.w700)),
      );
}

/// الإرسال إلى أشخاص بأسمائهم من قائمة الخادم (letter_recipient_options): لمن يكتب بالتسلسل هي من يحق له مخاطبته فقط (D155)
class _SendSheet extends ConsumerStatefulWidget {
  const _SendSheet({required this.id});
  final String id;

  @override
  ConsumerState<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends ConsumerState<_SendSheet> {
  List<Map<String, dynamic>>? _people;
  final Set<String> _picked = {};
  String _q = '';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(apiProvider).letterRecipientOptions().then((r) {
      if (mounted) setState(() => _people = r.cast<Map<String, dynamic>>());
    }, onError: (Object e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = (_people ?? const <Map<String, dynamic>>[])
        .where((p) => _q.trim().isEmpty || '${p['name']} ${p['title'] ?? ''} ${p['centers'] ?? ''}'.contains(_q.trim()))
        .take(30)
        .toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, MediaQuery.viewInsetsOf(context).bottom + 18),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('إرسال إلى', style: TextStyle(color: Brand.navy, fontSize: 19, fontWeight: FontWeight.w800)),
        const Text('يظهر هنا من يحق لك مخاطبته فقط', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
        const SizedBox(height: 10),
        TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(hintText: 'ابحث بالاسم أو المركز أو الصفة…', prefixIcon: Icon(Icons.search))),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: _people == null && _error == null
              ? const AsyncBody.loading()
              : ListView(shrinkWrap: true, children: [
                  for (final p in shown)
                    CheckboxListTile(
                      dense: true,
                      value: _picked.contains(p['id']),
                      activeColor: Brand.gold,
                      onChanged: (v) => setState(() => v == true ? _picked.add(p['id'] as String) : _picked.remove(p['id'])),
                      title: Text('${(p['honorific'] as String?)?.isNotEmpty == true ? '${p['honorific']} ' : ''}${p['name']}',
                          style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                      subtitle: Text([p['title'], p['centers']].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
                    ),
                  if (shown.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Center(child: Text('لا نتائج.'))),
                ]),
        ),
        if (_error != null) Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        PrimaryButton(
          label: _picked.isEmpty ? 'إرسال' : 'إرسال إلى ${_picked.length}',
          icon: Icons.send_outlined,
          busy: _busy,
          onPressed: _picked.isEmpty
              ? null
              : () async {
                  setState(() {
                    _busy = true;
                    _error = null;
                  });
                  try {
                    await ref.read(apiProvider).sendLetter(widget.id, _picked.toList());
                    if (context.mounted) {
                      showToast(context, 'أُرسل');
                      Navigator.pop(context, true);
                    }
                  } catch (e) {
                    setState(() => _error = ApiError.from(e).message);
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
        ),
      ]),
    );
  }
}

/// لإبقاء مرجع النص للمحرر (letterBodyText) في المكتبة نفسها
String letterText(Map<String, dynamic> l) => letterBodyText((l['body'] as List? ?? const []).cast<Map<String, dynamic>>());
