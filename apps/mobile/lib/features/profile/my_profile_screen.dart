import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/profile_gate.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../core/teacher_profile.dart';
import '../../data/outbox_op.dart' show ymd;
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../shell/account_screen.dart' show confirmSignOut;
import '../shell/sync_screen.dart' show SyncBanner;

/// ما في الخادم الآن: {profile, details, cv}. لا يُعرض نموذج فارغ عند فشل القراءة (حفظه كان سيمسح المحفوظ).
final myProfileProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(apiProvider).myProfile(), retry: (_, _) => null);

const _noReply = 'لم يصل رد من الخادم. ما كتبته باقٍ في الشاشة: تحقق من اتصال الإنترنت ثم أعد المحاولة';

/// «بياناتي» للمعلم (D277، spec/114 §4) كصفحة الموقع. [gate]: شاشة الإكمال الإلزامية قبل فتح التطبيق.
class MyProfileScreen extends ConsumerStatefulWidget {
  const MyProfileScreen({super.key, this.gate = false});
  final bool gate;

  @override
  ConsumerState<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends ConsumerState<MyProfileScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    if (!widget.gate) return;
    WidgetsBinding.instance.addObserver(this);
    // ما سُجّل قبل القفل يُرسل من هنا (الشاشات الأخرى لا تُفتح)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(syncProvider.notifier).syncNow();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// أكّد بياناته من الموقع ثم عاد: يُفتح التطبيق بلا حفظ ثانٍ
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(meProvider);
  }

  @override
  Widget build(BuildContext context) {
    // إبقاء me() مقروءة: هي التي ترفع القفل
    if (widget.gate) ref.watch(meProvider);
    final data = ref.watch(myProfileProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: widget.gate ? 'حدّث بياناتك' : 'بياناتي', onBack: widget.gate ? null : () => context.pop()),
        if (widget.gate) const SyncBanner(),
        Expanded(
          child: data.when(
            skipLoadingOnReload: true,
            loading: () => const AsyncBody.loading(),
            error: (e, _) => Column(children: [
              Expanded(child: AsyncBody.error(e, onRetry: () => ref.invalidate(myProfileProvider))),
              if (widget.gate) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: Text('يُفتح التطبيق بعد تحديث بياناتك، وهذا يحتاج اتصالاً بالإنترنت مرة واحدة.', textAlign: TextAlign.center, style: TextStyle(color: Brand.ink)),
                ),
                const _SignOut(),
              ],
            ]),
            data: (d) => _ProfileForm(data: d, gate: widget.gate),
          ),
        ),
      ]),
    );
  }
}

class _SignOut extends ConsumerWidget {
  const _SignOut();
  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.all(12),
        child: TextButton(onPressed: () => confirmSignOut(context, ref), child: const Text('تسجيل الخروج', style: TextStyle(color: Brand.inkMuted))),
      );
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({required this.data, required this.gate});
  final Map<String, dynamic> data;
  final bool gate;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _c = {for (final k in profileFieldTitles.keys) k: TextEditingController()};
  final _keys = {for (final k in profileFieldTitles.keys) k: GlobalKey()};
  String? _marital;
  String? _nationalId;
  bool _full = false;
  Map<String, String> _errors = {};
  String? _failure;
  bool _saved = false;
  bool _busy = false;

  String? _cvName;
  bool _cvBusy = false;
  String? _cvError;

  @override
  void initState() {
    super.initState();
    final p = (widget.data['profile'] as Map?) ?? const {};
    final d = (widget.data['details'] as Map?) ?? const {};
    String phone(Object? v) => '${v ?? ''}'.replaceFirst(RegExp(r'^\+'), '00');
    String pairs(Object? rows, String a, String b) => [
          for (final r in (rows as List? ?? const []).whereType<Map>()) r[b] == null || r[b] == '' ? '${r[a] ?? ''}' : '${r[a] ?? ''} | ${r[b]}',
        ].join('\n');
    _c['full_name']!.text = '${p['full_name'] ?? ''}';
    _c['phone']!.text = phone(p['phone']);
    _c['whatsapp']!.text = phone(d['whatsapp']);
    _c['birth_date']!.text = '${p['birth_date'] ?? ''}';
    for (final k in ['residence', 'qualification', 'specialization', 'quran_memorized_parts', 'quran_mastered_parts']) {
      _c[k]!.text = '${d[k] ?? ''}';
    }
    _c['tajweed_courses']!.text = pairs(d['tajweed_courses'], 'courseName', 'issuer');
    _c['quran_ijazat']!.text = pairs(d['quran_ijazat'], 'title', 'sanad');
    _marital = (d['marital_status'] as String?)?.trim();
    if (_marital == '') _marital = null;
    _nationalId = d['national_id'] as String?;
    _full = d['full_quran_mastered'] == true;
    _cvName = (widget.data['cv'] as Map?)?['name'] as String?;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final r = checkTeacherProfile({for (final e in _c.entries) e.key: e.value.text, 'marital_status': _marital ?? ''}, fullQuranMastered: _full, today: ymd(DateTime.now()));
    setState(() {
      _errors = r.errors;
      _failure = null;
      _saved = false;
    });
    if (r.errors.isNotEmpty) {
      final first = profileFieldTitles.keys.firstWhere(r.errors.containsKey);
      final at = _keys[first]!.currentContext;
      if (at != null) await Scrollable.ensureVisible(at, duration: const Duration(milliseconds: 250), alignment: 0.1);
      return;
    }
    setState(() => _busy = true);
    final uid = ref.read(currentUidProvider);
    try {
      await ref.read(apiProvider).saveMyProfile(r.args);
      if (!mounted) return;
      setState(() => _saved = true);
      ref.invalidate(meProvider);
      // الحفظ أكّد البيانات: يُرفع القفل فوراً ولا ينتظر me()
      if (uid != null) await setProfilePending(uid, false);
    } catch (e) {
      final err = ApiError.from(e);
      if (mounted) {
        setState(() => _failure = switch (err.code) {
              'network' => _noReply,
              'internal' => 'حدث عطل في الخادم، وليس الخطأ في بياناتك. ما كتبته باقٍ في الشاشة: أعد المحاولة بعد قليل، وإن تكرر ذلك فأرسل صورة هذه الشاشة إلى إدارة مركزك',
              _ => err.message,
            });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBirth() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(1920),
      lastDate: DateTime(now.year, now.month, now.day - 1),
      initialDate: DateTime.tryParse(_c['birth_date']!.text) ?? DateTime(1990),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (d != null && mounted) setState(() => _c['birth_date']!.text = ymd(d));
  }

  Future<void> _cvRun(Future<void> Function() action) async {
    setState(() {
      _cvBusy = true;
      _cvError = null;
    });
    try {
      await action();
    } catch (e) {
      final err = ApiError.from(e);
      if (mounted) setState(() => _cvError = err.code == 'network' ? _noReply : err.message);
    } finally {
      if (mounted) setState(() => _cvBusy = false);
    }
  }

  Future<void> _uploadCv() async {
    final String? path;
    try {
      path = await FlutterFileDialog.pickFile(params: const OpenFileDialogParams(mimeTypesFilter: cvMimeTypes));
    } on PlatformException catch (e) {
      setState(() => _cvError = e.code == 'activity_not_found'
          ? 'لا يوجد في جهازك تطبيق لاختيار الملفات. ارفع السيرة الذاتية من موقع الأكاديمية'
          : 'تعذّر فتح الملف. انسخه إلى ذاكرة الهاتف ثم اختره من جديد');
      return;
    }
    if (path == null || !mounted) return;
    final file = File(path);
    final name = path.split(RegExp(r'[/\\]')).last;
    await _cvRun(() async {
      try {
        final problem = cvProblem(name, await file.length());
        if (problem != null) throw ApiError('validation_failed', text: problem);
        final saved = await ref.read(apiProvider).uploadMyCv(await file.readAsBytes(), name);
        if (mounted) setState(() => _cvName = saved);
      } finally {
        // نسخة مؤقتة صنعها منتقي الملفات، لا ملف المعلم الأصلي
        if (Platform.isAndroid) file.delete().ignore();
      }
    });
  }

  Future<void> _deleteCv() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف السيرة الذاتية'),
        content: Text('سيُحذف الملف «$_cvName» من ملفك في الأكاديمية.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _cvRun(() async {
      await ref.read(apiProvider).deleteMyCv();
      if (mounted) setState(() => _cvName = null);
    });
  }

  Widget _field(String k, {bool required = false, String? hint, TextInputType? type, bool ltr = false, int lines = 1, Widget? below}) {
    final error = _errors[k];
    return Padding(
      key: _keys[k],
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Label(profileFieldTitles[k]!, required: required),
        TextField(
          key: ValueKey('tp-$k'),
          controller: _c[k],
          keyboardType: type,
          textDirection: ltr ? TextDirection.ltr : null,
          minLines: lines,
          maxLines: lines,
          onChanged: k == 'phone' || k == 'whatsapp' ? (_) => setState(() {}) : null,
          decoration: InputDecoration(error: error == null ? null : _ErrorText(error), helperText: hint, helperMaxLines: 2),
        ),
        ?below,
      ]),
    );
  }

  String _phoneHint(String k) {
    final p = savedPhonePreview(_c[k]!.text);
    return p == null ? 'اكتبه مثل 0599123456 أو 00970599123456' : 'سيُحفظ هكذا: \u2066$p\u2069';
  }

  @override
  Widget build(BuildContext context) {
    const marital = {'single': 'أعزب / عزباء', 'married': 'متزوج / متزوجة', 'other': 'أخرى'};
    final birthError = _errors['birth_date'];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.gate) ...[
          const CardBox(
            color: Brand.goldSoft,
            stripe: Brand.gold,
            child: Text(
              'راجع بياناتك وصحّح ما تغيّر منها ثم احفظها. الاسم ورقم الجوال ورقم الواتساب مطلوبة، والباقي اختياري. لا يُفتح التطبيق ولا التسجيل فيه قبل الحفظ، ويُطلب ذلك مرة واحدة.',
              style: TextStyle(color: Brand.ink, height: 1.7),
            ),
          ),
          const SizedBox(height: 14),
        ],
        CardBox(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _field('full_name', required: true),
            _field('phone', required: true, type: TextInputType.phone, ltr: true, hint: _phoneHint('phone')),
            _field(
              'whatsapp',
              required: true,
              type: TextInputType.phone,
              ltr: true,
              hint: _phoneHint('whatsapp'),
              below: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(onPressed: () => setState(() => _c['whatsapp']!.text = _c['phone']!.text), child: const Text('هو رقم الجوال نفسه', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700))),
              ),
            ),
            if (_nationalId != null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Text('رقم الهوية : ', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
                    Text(_nationalId!, textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                  ]),
                  const Text('إن كان فيه خطأ فاطلب تصحيحه من إدارة مركزك.', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
                ]),
              ),
            Padding(
              key: _keys['birth_date'],
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const _Label('تاريخ الميلاد'),
                InkWell(
                  onTap: _pickBirth,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      error: birthError == null ? null : _ErrorText(birthError),
                      suffixIcon: _c['birth_date']!.text.isEmpty
                          ? const Icon(Icons.calendar_month_outlined, color: Brand.navy)
                          : IconButton(tooltip: 'مسح التاريخ', icon: const Icon(Icons.close, color: Brand.inkMuted), onPressed: () => setState(() => _c['birth_date']!.clear())),
                    ),
                    child: Text(_c['birth_date']!.text.isEmpty ? 'غير محدد' : _c['birth_date']!.text, style: TextStyle(color: _c['birth_date']!.text.isEmpty ? Brand.inkMuted : Brand.ink)),
                  ),
                ),
              ]),
            ),
            const _Label('الحالة الاجتماعية'),
            DropdownButtonFormField<String?>(
              initialValue: _marital,
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: null, child: Text('غير محددة')),
                for (final e in marital.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                if (_marital != null && !marital.containsKey(_marital)) DropdownMenuItem(value: _marital, child: Text(_marital!)),
              ],
              onChanged: (v) => _marital = v,
            ),
            const SizedBox(height: 16),
            _field('residence'),
            _field('qualification'),
            _field('specialization'),
            _field('quran_memorized_parts', type: TextInputType.number),
            _field('quran_mastered_parts', type: TextInputType.number),
            CheckboxListTile(
              value: _full,
              onChanged: (v) => setState(() => _full = v ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('مثبت للقرآن كاملاً', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 8),
            _field('tajweed_courses', lines: 3, hint: 'سطر لكل دورة: الدورة | الجهة'),
            _field('quran_ijazat', lines: 3, hint: 'سطر لكل إجازة: الإجازة | السند'),
          ]),
        ),
        const SizedBox(height: 14),
        CardBox(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const _Label('السيرة الذاتية CV (اختياري)'),
            const Text('PDF أو Word أو صورة، حتى 5 ميجابايت. تُرفع فور اختيارها، وتراها أنت وإدارة مركزك والأكاديمية.', style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
            const SizedBox(height: 12),
            if (_cvName != null)
              Row(children: [
                const Icon(Icons.description_outlined, color: Brand.navy),
                const SizedBox(width: 8),
                Expanded(child: Text(_cvName!, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
                TextButton(onPressed: _cvBusy ? null : _deleteCv, child: Text('حذف', style: TextStyle(color: StatusColors.bad.fg))),
              ]),
            OutlineBtn(
              label: _cvBusy ? 'جارٍ التنفيذ…' : _cvName == null ? 'اختيار ملف' : 'استبدال الملف',
              icon: Icons.upload_file_outlined,
              onPressed: _cvBusy ? null : _uploadCv,
            ),
            if (_cvError != null) Padding(padding: const EdgeInsets.only(top: 8), child: _ErrorText(_cvError!)),
          ]),
        ),
        const SizedBox(height: 16),
        if (_errors.isNotEmpty)
          _Notice(StatusColors.bad, 'لم تُحفظ البيانات. صحّح ما يلي ثم اضغط حفظ:', [for (final k in profileFieldTitles.keys) if (_errors[k] != null) '• ${_errors[k]}'])
        else if (_failure != null)
          _Notice(StatusColors.bad, 'لم تُحفظ البيانات.', [_failure!])
        else if (_saved)
          const _Notice(StatusColors.ok, 'حُفظت بياناتك.', []),
        PrimaryButton(label: widget.gate ? 'حفظ وفتح التطبيق' : 'حفظ بياناتي', busy: _busy, onPressed: _save),
        if (widget.gate) const _SignOut(),
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.required = false});
  final String text;
  final bool required;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: text, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          if (required) TextSpan(text: ' (مطلوب)', style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        ])),
      );
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(color: StatusColors.bad.fg, fontSize: 13, fontWeight: FontWeight.w700));
}

class _Notice extends StatelessWidget {
  const _Notice(this.color, this.title, this.lines);
  final StatusColor color;
  final String title;
  final List<String> lines;
  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: color.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: color.bd)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: color.fg, fontWeight: FontWeight.w700)),
            for (final l in lines) Padding(padding: const EdgeInsets.only(top: 6), child: Text(l, style: TextStyle(color: color.fg))),
          ]),
        ),
      );
}
