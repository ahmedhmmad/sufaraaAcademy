import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/signature_image.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'top_bar.dart';

/// «أمان الحساب والتوقيع» بتصميم Figma الثاني (D158 م-ج، ت-6): التحقق بخطوتين (TOTP كالويب)، و«توقيعي» برسم وكلمة المرور
/// (spec/44، D126). التوقيع يُحفظ في خادم التطبيق نفسه، ومن فعّل التحقق بخطوتين لا يغيّره إلا من جلسة أدخل فيها الرمز.
final mySignatureProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(apiProvider).mySignature());

class SecurityScreen extends ConsumerWidget {
  const SecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(
          backgroundColor: Brand.paper,
          surfaceTintColor: Brand.paper,
          title: const Text('أمان الحساب', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: const [
          PageTitle(kicker: 'أمان الحساب', title: 'التوقيع والتحقق'),
          _TwoFactor(),
          SizedBox(height: 14),
          _Signature(),
        ]),
      );
}

// ------------------------------------------------------------------ التحقق بخطوتين
class _TwoFactor extends ConsumerStatefulWidget {
  const _TwoFactor();

  @override
  ConsumerState<_TwoFactor> createState() => _TwoFactorState();
}

class _TwoFactorState extends ConsumerState<_TwoFactor> {
  bool _loading = true;
  String? _verifiedId;
  AuthMFAEnrollResponse? _enroll;
  bool _disabling = false;
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _done;

  GoTrueMFAApi get _mfa => ref.read(supabaseProvider).auth.mfa;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final f = await _mfa.listFactors();
      setState(() => _verifiedId = f.totp.where((x) => x.status == FactorStatus.verified).firstOrNull?.id);
    } catch (_) {
      setState(() => _error = 'تعذر تحميل حالة التحقق بخطوتين');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      // عوامل لم يكتمل تسجيلها: تُحذف قبل تسجيل جديد (كالويب)
      final list = await _mfa.listFactors();
      for (final f in list.all.where((x) => x.factorType == FactorType.totp && x.status != FactorStatus.verified)) {
        await _mfa.unenroll(f.id);
      }
      final e = await _mfa.enroll(factorType: FactorType.totp, friendlyName: 'أكاديمية سفراء القرآن');
      setState(() {
        _enroll = e;
        _code.clear();
      });
    } catch (_) {
      setState(() => _error = 'تعذر بدء التفعيل، أعد المحاولة');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) return setState(() => _error = 'أدخل الرمز المكوّن من 6 أرقام');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_enroll != null) {
        await _mfa.challengeAndVerify(factorId: _enroll!.id, code: _code.text.trim());
        setState(() {
          _enroll = null;
          _done = 'فُعِّل التحقق بخطوتين لحسابك. سيُطلب الرمز عند كل دخول جديد.';
        });
      } else if (_verifiedId != null) {
        // إثبات الحيازة أولاً (aal2)، ثم الحذف
        await _mfa.challengeAndVerify(factorId: _verifiedId!, code: _code.text.trim());
        await _mfa.unenroll(_verifiedId!);
        await ref.read(supabaseProvider).auth.refreshSession();
        setState(() {
          _disabling = false;
          _done = 'عُطِّل التحقق بخطوتين لحسابك.';
        });
      }
      _code.clear();
      await _load();
    } on AuthException {
      setState(() => _error = 'الرمز غير صحيح أو منتهٍ، جرّب رمزاً جديداً');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = _verifiedId != null;
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const IconTile(Icons.shield_outlined),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('التحقق بخطوتين', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 16)),
              Text('أضف طبقة حماية إضافية إلى حسابك عند تسجيل الدخول.', style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
          if (!_loading)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: on ? StatusColors.ok.bg : Brand.navyLight, borderRadius: BorderRadius.circular(20)),
              child: Text(on ? 'مفعّل' : 'غير مفعّل', style: TextStyle(color: on ? StatusColors.ok.fg : Brand.inkMuted, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ]),
        const SizedBox(height: 12),
        if (_loading)
          const SizedBox(height: 40, child: AsyncBody.loading())
        else if (_enroll != null) ...[
          const Text('1) افتح تطبيق المصادقة (Google Authenticator أو Microsoft Authenticator) وأضف الحساب بالزر أدناه أو بالمفتاح.',
              style: TextStyle(color: Brand.ink, height: 1.6)),
          const SizedBox(height: 8),
          OutlineBtn(
            label: 'إضافة إلى تطبيق المصادقة',
            icon: Icons.open_in_new,
            onPressed: () async {
              final ok = await launchUrl(Uri.parse(_enroll!.totp!.uri), mode: LaunchMode.externalApplication);
              if (!ok && context.mounted) showToast(context, 'لم يُعثر على تطبيق مصادقة؛ انسخ المفتاح وأضفه يدوياً', error: true);
            },
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: SelectableText(_enroll!.totp!.secret,
                  textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700, letterSpacing: 1)),
            ),
            IconButton(
              tooltip: 'نسخ المفتاح',
              onPressed: () => Clipboard.setData(ClipboardData(text: _enroll!.totp!.secret)),
              icon: const Icon(Icons.copy, color: Brand.navy),
            ),
          ]),
          const SizedBox(height: 8),
          const Text('2) اكتب الرمز المكوّن من 6 أرقام الذي يظهر فيه:', style: TextStyle(color: Brand.ink)),
          const SizedBox(height: 6),
          _codeField(),
          const SizedBox(height: 10),
          PrimaryButton(label: 'تأكيد التفعيل', busy: _busy, onPressed: _confirm),
          TextButton(onPressed: () => setState(() => _enroll = null), child: const Text('إلغاء')),
        ] else if (_disabling) ...[
          const Text('لتعطيل التحقق بخطوتين أدخل الرمز الحالي من تطبيق المصادقة:', style: TextStyle(color: Brand.ink)),
          const SizedBox(height: 6),
          _codeField(),
          const SizedBox(height: 10),
          OutlineBtn(label: 'تعطيل التحقق بخطوتين', onPressed: _busy ? null : _confirm),
          TextButton(onPressed: () => setState(() => _disabling = false), child: const Text('إلغاء')),
        ] else if (on)
          OutlineBtn(label: 'تعطيل', onPressed: () => setState(() => _disabling = true))
        else
          PrimaryButton(label: 'تفعيل', icon: Icons.shield_outlined, busy: _busy, onPressed: _start),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
        if (_done != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_done!, style: TextStyle(color: StatusColors.ok.fg, fontWeight: FontWeight.w700))),
      ]),
    );
  }

  Widget _codeField() => TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 6,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.w800, color: Brand.navy),
        decoration: const InputDecoration(counterText: ''),
      );
}

// ------------------------------------------------------------------ توقيعي
class _Signature extends ConsumerStatefulWidget {
  const _Signature();

  @override
  ConsumerState<_Signature> createState() => _SignatureState();
}

class _SignatureState extends ConsumerState<_Signature> {
  final _strokes = <List<Offset>>[];
  final _password = TextEditingController();
  // أطول من قبل (D185: «المساحة غير كافية من الأعلى والأسفل»)
  Size _padSize = const Size(600, 340);
  bool _drawing = false;
  bool _busy = false;
  String? _error;
  Uint8List? _preview;
  /// توقيع من صورة بعد إزالة خلفيتها (D161 س-ج)
  Uint8List? _photo;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  /// صورة من الكاميرا أو المعرض، تُزال خلفيتها في الجهاز وتُعرض للتأكيد قبل الحفظ
  Future<void> _fromPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source, maxWidth: 2000, imageQuality: 95);
    if (picked == null) return;
    setState(() => _busy = true);
    try {
      // خارج خيط الواجهة: صورة الكاميرا كبيرة
      final png = await compute(signatureFromPhoto, await picked.readAsBytes());
      if (png == null) {
        if (mounted) showToast(context, 'لم يُعثر على توقيع في الصورة؛ صوّر التوقيع قريباً على ورقة بيضاء', error: true);
        return;
      }
      setState(() {
        _photo = png;
        _strokes.clear();
        _drawing = true;
        _error = null;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// الرسم صورة PNG بخلفية شفافة وحبر كحلي (كـ DrawPad في الويب)
  Future<Uint8List> _png() async {
    const w = 600.0, h = 340.0;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, w, h));
    canvas.scale(w / _padSize.width, h / _padSize.height);
    _SigPainter(_strokes).paint(canvas, _padSize);
    final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).saveSignature(_photo ?? await _png(), _password.text);
      _password.clear();
      setState(() {
        _strokes.clear();
        _photo = null;
        _drawing = false;
      });
      ref.invalidate(mySignatureProvider);
      if (mounted) showToast(context, 'حُفظ توقيعك');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final pw = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف توقيعي'),
        content: TextField(controller: pw, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || pw.text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).deleteSignature(pw.text);
      setState(() => _preview = null);
      ref.invalidate(mySignatureProvider);
      if (mounted) showToast(context, 'حُذف توقيعك');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(mySignatureProvider);
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconTile(Icons.draw_outlined, gold: true),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('توقيعي', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 16)),
              Text('يظهر في الكتب والمحاضر التي تعتمدها أنت فقط.', style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        ...state.when(
          loading: () => [const SizedBox(height: 40, child: AsyncBody.loading())],
          error: (e, _) => [Text(ApiError.from(e).message, style: TextStyle(color: StatusColors.bad.fg))],
          data: (s) {
            if (s['can_upload'] != true) return [const Text('التوقيع للموظفين النشطين.', style: TextStyle(color: Brand.inkMuted))];
            final has = s['has'] == true && s['disabled'] != true;
            return [
              Text(
                s['disabled'] == true
                    ? 'أوقفت الإدارة توقيعك${s['disabled_reason'] != null ? ': ${s['disabled_reason']}' : ''}. ارسمه من جديد ليُستعمل.'
                    : has
                        ? 'لك توقيع محفوظ${s['legacy'] == true ? ' (رفعته الإدارة سابقاً: راجعه أو ارسم توقيعك بنفسك)' : ''}.'
                        : 'لا توقيع محفوظ بعد.',
                style: TextStyle(color: s['disabled'] == true ? StatusColors.bad.fg : has ? StatusColors.ok.fg : Brand.goldText, fontWeight: FontWeight.w700),
              ),
              if (has) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: OutlineBtn(
                      label: _preview == null ? 'معاينة توقيعي' : 'إخفاء المعاينة',
                      onPressed: _busy
                          ? null
                          : () async {
                              if (_preview != null) return setState(() => _preview = null);
                              final b = await ref.read(apiProvider).mySignatureImage();
                              if (mounted) setState(() => _preview = b);
                            },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: OutlineBtn(label: 'حذف توقيعي', icon: Icons.delete_outline, onPressed: _busy ? null : _remove)),
                ]),
                if (_preview != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
                    child: Image.memory(_preview!, height: 120),
                  ),
              ],
              const SizedBox(height: 12),
              if (!_drawing) ...[
                PrimaryButton(label: has ? 'رسم توقيع جديد' : 'رسم توقيعي', icon: Icons.draw_outlined, onPressed: () => setState(() => _drawing = true)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: OutlineBtn(label: 'التقاط صورة', icon: Icons.photo_camera_outlined, onPressed: _busy ? null : () => _fromPhoto(ImageSource.camera))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlineBtn(label: 'اختيار صورة', icon: Icons.image_outlined, onPressed: _busy ? null : () => _fromPhoto(ImageSource.gallery))),
                ]),
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('وقّع على ورقة بيضاء بقلم داكن وصوّرها قريباً؛ تُزال الخلفية ويبقى التوقيع.', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
                ),
              ] else ...[
                if (_photo != null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.gold, width: 2)),
                    child: Image.memory(_photo!, height: 140),
                  )
                else
                LayoutBuilder(builder: (_, c) {
                  _padSize = Size(c.maxWidth, c.maxWidth * 340 / 600);
                  return GestureDetector(
                    onPanStart: (d) => setState(() => _strokes.add([d.localPosition])),
                    onPanUpdate: (d) => setState(() => _strokes.last.add(d.localPosition)),
                    child: Container(
                      width: _padSize.width,
                      height: _padSize.height,
                      decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.gold, width: 2)),
                      child: _strokes.isEmpty
                          ? const Center(child: Text('ارسم توقيعك داخل المساحة', style: TextStyle(color: Brand.inkMuted)))
                          : CustomPaint(painter: _SigPainter(_strokes)),
                    ),
                  );
                }),
                if (_photo == null) TextButton(onPressed: () => setState(_strokes.clear), child: const Text('مسح الرسم')),
                if (_photo != null) const SizedBox(height: 8),
                TextField(
                  controller: _password,
                  obscureText: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'كلمة المرور لتأكيد الحفظ'),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: 'حفظ التوقيع',
                  busy: _busy,
                  onPressed: (_strokes.isEmpty && _photo == null) || _password.text.isEmpty ? null : _save,
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _drawing = false;
                    _strokes.clear();
                    _photo = null;
                    _password.clear();
                  }),
                  child: const Text('إلغاء'),
                ),
              ],
            ];
          },
        ),
      ]),
    );
  }
}

class _SigPainter extends CustomPainter {
  _SigPainter(this.strokes);
  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Brand.navy
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawPoints(ui.PointMode.points, s, p);
        continue;
      }
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (final o in s.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_SigPainter old) => true;
}
