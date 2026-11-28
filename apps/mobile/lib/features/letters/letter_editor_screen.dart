import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/letters.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'archive_screen.dart' show lettersCountsProvider;
import 'letter_screen.dart' show letterProvider;

/// كتاب أو تعميم جديد أو تعديل مسودته (Editor في الويب؛ D158 م-ج): النوع والعنوان والموضوع والمخاطَب والتحية والنص والختام
/// وجهة الإصدار والموقّع. من يكتب بالتسلسل (D155) موقّعه هو وحده (الخادم يعيده وحده ويرفض غيره).
final signerOptionsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(
  (ref) async => (await ref.watch(apiProvider).letterSignerOptions()).cast<Map<String, dynamic>>(),
);

class LetterEditorScreen extends ConsumerWidget {
  const LetterEditorScreen({super.key, this.id});
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(signerOptionsProvider);
    final letter = id == null ? null : ref.watch(letterProvider(id!));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: Text(id == null ? 'كتاب جديد' : 'تعديل الكتاب', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: options.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(signerOptionsProvider)),
        data: (o) {
          if (letter == null) return _Editor(options: o);
          return letter.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(letterProvider(id!))),
            data: (l) => l == null ? const AsyncBody.empty('المسودة غير موجودة') : _Editor(options: o, letter: l),
          );
        },
      ),
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.options, this.letter});
  final List<Map<String, dynamic>> options;
  final Map<String, dynamic>? letter;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  Map<String, dynamic>? get _l => widget.letter;
  late String _kind = _l?['kind'] == 'circular' ? 'circular' : 'letter';
  late final _title = TextEditingController(text: _l?['title'] as String? ?? 'كتاب');
  late final _subject = TextEditingController(text: _l?['subject'] as String? ?? '');
  late final _addressee = TextEditingController(text: _l?['addressee'] as String? ?? '');
  late final _greeting = TextEditingController(text: _l?['greeting'] as String? ?? letterDefaults.greeting);
  late final _body = TextEditingController(text: _l == null ? '' : letterBodyText((_l!['body'] as List? ?? const []).cast<Map<String, dynamic>>()));
  late final _closing = TextEditingController(text: _l?['closing'] as String? ?? letterDefaults.closing);
  late final _issuer = TextEditingController(text: _l?['issuer_line'] as String? ?? letterDefaults.issuerLine);
  late String? _signer = ((_l?['signers'] as List?)?.cast<Map>().firstOrNull?['user_id'] as String?) ?? (widget.options.length == 1 ? widget.options.first['id'] as String : null);
  late final _signerTitle = TextEditingController(
    text: ((_l?['signers'] as List?)?.cast<Map>().firstOrNull?['title'] as String?) ?? (widget.options.length == 1 ? widget.options.first['title'] as String? ?? '' : ''),
  );
  bool _busy = false;
  String? _error;

  Map<String, dynamic>? get _counts => ref.watch(lettersCountsProvider).value;
  bool get _hierarchyOnly => _counts?['hierarchy_only'] == true;
  bool get _canCircular => _counts?['can_circular'] != false;
  // D202: نص بتنسيق متقدم يبقى كما هو ويُعدَّل من الموقع، وتُعدَّل هنا بقية الحقول
  late final bool _richBody = _l != null && hasRichFormatting((_l!['body'] as List? ?? const []).cast<Map<String, dynamic>>());

  @override
  void dispose() {
    for (final c in [_title, _subject, _addressee, _greeting, _body, _closing, _issuer, _signerTitle]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final blocks = _richBody ? (_l!['body'] as List).cast<Map<String, dynamic>>() : parseLetterBody(_body.text);
    if (_title.text.trim().length < 2) return setState(() => _error = 'اكتب العنوان');
    if (blocks.isEmpty) return setState(() => _error = 'اكتب نص الكتاب');
    if (_signer == null) return setState(() => _error = 'اختر الموقّع');
    if (_signerTitle.text.trim().length < 2) return setState(() => _error = 'اكتب صفة الموقّع');
    final opt = widget.options.where((o) => o['id'] == _signer).firstOrNull;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiProvider).saveLetter({
        'p_id': _l?['id'],
        'p_kind': _kind,
        'p_title': _title.text.trim(),
        'p_subject': _subject.text.trim(),
        'p_addressee': _addressee.text.trim(),
        'p_greeting': _greeting.text.trim(),
        'p_body': blocks,
        'p_closing': _closing.text.trim(),
        'p_issuer_line': _hierarchyOnly ? null : _issuer.text.trim(),
        'p_signers': [
          {'user_id': _signer, 'title': _signerTitle.text.trim(), 'honorific': opt?['honorific'] ?? ''},
        ],
        'p_meta': <String, dynamic>{},
      });
      if (_l != null) ref.invalidate(letterProvider(_l!['id'] as String));
      if (!mounted) return;
      showToast(context, 'حُفظت المسودة، اعتمدها بتوقيعك ثم أصدرها');
      _l == null ? context.pushReplacement('/letters/${r['id']}') : context.pop();
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _f(String label, Widget child, {String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
          if (hint != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(hint, style: const TextStyle(color: Brand.inkMuted, fontSize: 12))),
        ]),
      );

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: [
        // D161 ب-7: التعميم لمن يملك circulars.send (مسحوبة من المعلم في شاشة الصلاحيات)
        if (_canCircular || _kind == 'circular')
          _f(
            'النوع',
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'letter', label: Text('كتاب')), ButtonSegment(value: 'circular', label: Text('تعميم'))],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
          ),
        _f('العنوان', TextField(controller: _title)),
        _f('الموضوع', TextField(controller: _subject), hint: 'مثل: بشأن تثبيت أسماء العاملين'),
        _f('المخاطَب', TextField(controller: _addressee), hint: 'مثل: الأخ الفاضل/ مشرف المركز'),
        _f('التحية', TextField(controller: _greeting)),
        _f(
          'نص الكتاب',
          TextField(controller: _body, minLines: 6, maxLines: 14, readOnly: _richBody),
          hint: _richBody
              ? 'في هذا النص تنسيق متقدم (حجم الخط أو اللون أو دمج الخلايا…) فيُعدَّل من الموقع ليبقى تنسيقه؛ وتُعدَّل هنا بقية الحقول.'
              : 'سطر لكل فقرة. «أولًا: …» أو «## » عنوان، و«- » بند مرقّم، و«• » بند نقطي، و«>> » سطر في الوسط، و**عريض** و__تسطير__.',
        ),
        _f('الختام', TextField(controller: _closing, minLines: 2, maxLines: 4)),
        // D161 ب-6: من يكتب بالتسلسل هو المُصدِر نفسه، فلا «جهة إصدار»
        if (!_hierarchyOnly) _f('جهة الإصدار', TextField(controller: _issuer)),
        _f(
          'الموقّع',
          widget.options.length == 1
              ? Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
                  child: Text('${widget.options.first['name']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                )
              : DropdownButtonFormField<String>(
                  initialValue: _signer,
                  isExpanded: true,
                  hint: const Text('اختر من الموقع'),
                  items: [
                    for (final o in widget.options)
                      DropdownMenuItem(value: o['id'] as String, child: Text('${o['name']}${o['has_signature'] == true ? ' ✎' : ''}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() {
                    _signer = v;
                    final t = widget.options.where((o) => o['id'] == v).firstOrNull?['title'] as String?;
                    if (t != null && t.isNotEmpty) _signerTitle.text = t;
                  }),
                ),
        ),
        _f('صفة الموقّع', TextField(controller: _signerTitle), hint: 'تعديل الكتاب بعد الحفظ يُسقط التوقيعات ليُعتمد من جديد.'),
        if (_error != null) Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        PrimaryButton(label: 'حفظ المسودة', icon: Icons.save_outlined, busy: _busy, onPressed: _save),
      ]);
}
