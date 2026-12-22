import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app.dart' show loginInProgress, mfaPending, passwordChangePending;
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/identity.dart';
import '../../core/profile_gate.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/privacy_policy_link.dart';

/// الدخول باسم المستخدم أو البريد أو الجوال (spec/11، و51 §2). لا استعادة ذاتية ولا بريد (D31).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _id = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _current = TextEditingController();
  final _newPass = TextEditingController();
  final _confirm = TextEditingController();
  bool _mustChange = false;
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  /// عامل التحقق بخطوتين الذي ينتظر رمزه (D158 م-ج)؛ null في خطوة كلمة المرور
  String? _factorId;

  @override
  void initState() {
    super.initState();
    // فُتح التطبيق وجلسته تنتظر الرمز: خطوة الرمز مباشرة
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await _checkMfa()) return;
      // جلسة قائمة لحساب أُعيد تعيين كلمته: نموذج التغيير مباشرة
      if (ref.read(supabaseProvider).auth.currentSession != null && passwordChangePending.value && mounted) {
        setState(() => _mustChange = true);
      }
    });
  }

  Future<bool> _checkMfa() async {
    final auth = ref.read(supabaseProvider).auth;
    if (auth.currentSession == null || !mfaPending(auth)) return false;
    final f = await auth.mfa.listFactors();
    final id = f.totp.where((x) => x.status == FactorStatus.verified).firstOrNull?.id;
    if (mounted) setState(() => _factorId = id);
    return id != null;
  }

  /// بعد الدخول (وبعد الرمز إن لزم): تغيير الكلمة الإلزامي على الويب، ومن يلزمه التحقق بخطوتين ولم يفعّله يفعّله على الويب
  Future<void> _afterSignIn() async {
    final me = await ref.read(apiProvider).me();
    if (mustChangePassword(me)) {
      // تغيير الكلمة من التطبيق نفسه: تبقى الجلسة والتوجيه عند شاشة الدخول حتى يتم
      passwordChangePending.value = true;
      if (mounted) {
        setState(() {
          _factorId = null;
          _mustChange = true;
          _error = null;
        });
      }
    } else if (me['mfa_required'] == true && me['aal'] != 'aal2') {
      await signOut(ref);
      setState(() {
        _factorId = null;
        _error = 'حسابك يتطلب التحقق بخطوتين؛ فعّله أولاً من موقع الأكاديمية، ثم ادخل من التطبيق';
      });
    } else {
      // D277: يُعرف القفل قبل فتح الرئيسية
      final uid = ref.read(supabaseProvider).auth.currentUser?.id;
      if (uid != null) await setProfilePending(uid, teacherProfilePending(me));
    }
  }

  Future<void> _verify() async {
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) {
      setState(() => _error = 'أدخل الرمز المكوّن من 6 أرقام');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      loginInProgress.value = true;
      await ref.read(supabaseProvider).auth.mfa.challengeAndVerify(factorId: _factorId!, code: _code.text.trim());
      await _afterSignIn();
    } on AuthException {
      setState(() => _error = 'الرمز غير صحيح أو منتهٍ، جرّب رمزاً جديداً');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      loginInProgress.value = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    final current = _password.text.isNotEmpty ? _password.text : _current.text;
    if (current.isEmpty) return setState(() => _error = 'اكتب كلمة المرور الحالية (المؤقتة)');
    if (_newPass.text.length < 8) return setState(() => _error = 'كلمة المرور الجديدة 8 أحرف على الأقل');
    if (_newPass.text != _confirm.text) return setState(() => _error = 'كلمتا المرور غير متطابقتين');
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ref.read(supabaseProvider).auth;
    final email = auth.currentSession?.user.email;
    try {
      await ref.read(apiProvider).changePassword(current, _newPass.text);
      if (email == null) throw ApiError('unauthenticated');
      // الخادم يُبقي هذه الجلسة ويُخرج غيرها؛ ندخل من جديد بالكلمة الجديدة لجلسة نظيفة
      loginInProgress.value = true;
      passwordChangePending.value = false;
      await auth.signInWithPassword(email: email, password: _newPass.text);
      _password.text = _newPass.text;
      setState(() => _mustChange = false);
      if (await _checkMfa()) return;
      await _afterSignIn();
    } catch (e) {
      final err = ApiError.from(e);
      final msg = err.reason == 'wrong_current_password'
          ? 'كلمة المرور الحالية غير صحيحة'
          : err.reason == 'same_password'
              ? 'اختر كلمة مرور مختلفة عن الحالية'
              : err.reason == 'default_password'
                  ? 'هذه كلمة المرور الافتراضية؛ اختر كلمة خاصة بك'
                  : err.message;
      if (mounted) setState(() => _error = msg);
    } finally {
      loginInProgress.value = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final email = resolveLoginEmail(_id.text, academyDomain);
    if (email == null || _password.text.isEmpty) {
      setState(() => _error = 'اكتب رقم الهوية أو اسم المستخدم، وكلمة المرور');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ref.read(supabaseProvider).auth;
    try {
      loginInProgress.value = true;
      await auth.signInWithPassword(email: email, password: _password.text);
      // من فعّل التحقق بخطوتين: خطوة الرمز قبل الدخول (D158 م-ج)؛ والتوجيه يبقيه هنا حتى يُدخله
      if (await _checkMfa()) return;
      await _afterSignIn();
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      loginInProgress.value = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _id.dispose();
    _password.dispose();
    _code.dispose();
    _current.dispose();
    _newPass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// خطوة كلمة المرور: اسم المستخدم وكلمة المرور
  List<Widget> _credentials() => [
        const Text('رقم الهوية أو اسم المستخدم :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        TextField(
          controller: _id,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.username],
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 18),
        const Text('كلمة المرور :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        TextField(
          controller: _password,
          obscureText: _hidden,
          textDirection: TextDirection.ltr,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            suffixIcon: IconButton(
              tooltip: _hidden ? 'إظهار' : 'إخفاء',
              icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: Brand.inkMuted),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: Brand.navyDeep,
            padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 48, 24, 48),
            child: Column(children: [
              // شعار الأكاديمية (D185): خلفيته بيضاء، فيوضع في دائرة بيضاء بإطار ذهبي
              Container(
                width: 112,
                height: 112,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: Brand.white, shape: BoxShape.circle, border: Border.all(color: Brand.gold, width: 2)),
                child: ClipOval(child: Image.asset('assets/logo-224.webp', fit: BoxFit.contain)),
              ),
              const SizedBox(height: 16),
              const Text('أكاديمية سفراء القرآن',
                  style: TextStyle(color: Brand.white, fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text('تطبيق المعلم', style: TextStyle(color: Brand.goldLight, fontSize: 15)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: AutofillGroup(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_factorId != null) ...[
                  const Text('رمز التحقق بخطوتين :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 6),
                  const Text('افتح تطبيق المصادقة واكتب الرمز المكوّن من 6 أرقام.', style: TextStyle(color: Brand.inkMuted)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _code,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => _verify(),
                    style: const TextStyle(fontSize: 24, letterSpacing: 8, fontWeight: FontWeight.w800, color: Brand.navy),
                    decoration: const InputDecoration(counterText: ''),
                  ),
                ] else if (_mustChange) ...[
                  const Text('غيّر كلمة المرور', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 18)),
                  const SizedBox(height: 6),
                  const Text('كلمة المرور الحالية مؤقتة؛ اختر كلمة جديدة (8 أحرف على الأقل) لتكمل.', style: TextStyle(color: Brand.inkMuted)),
                  const SizedBox(height: 14),
                  if (_password.text.isEmpty) ...[
                    const Text('كلمة المرور الحالية :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 8),
                    TextField(controller: _current, obscureText: true, textDirection: TextDirection.ltr),
                    const SizedBox(height: 14),
                  ],
                  const Text('كلمة المرور الجديدة :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 8),
                  TextField(controller: _newPass, obscureText: true, textDirection: TextDirection.ltr),
                  const SizedBox(height: 14),
                  const Text('أعد كتابتها :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 8),
                  TextField(controller: _confirm, obscureText: true, textDirection: TextDirection.ltr, onSubmitted: (_) => _changePassword()),
                ] else ..._credentials(),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: StatusColors.bad.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: StatusColors.bad.bd),
                    ),
                    child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg)),
                  ),
                ],
                const SizedBox(height: 24),
                PrimaryButton(
                  label: _mustChange ? 'حفظ والمتابعة' : _factorId != null ? 'تحقق' : 'دخول',
                  icon: Icons.login,
                  busy: _busy,
                  onPressed: _mustChange ? _changePassword : _factorId != null ? _verify : _submit,
                ),
                if (_mustChange)
                  TextButton(
                    onPressed: () async {
                      passwordChangePending.value = false;
                      await signOut(ref);
                      if (mounted) {
                        setState(() {
                          _mustChange = false;
                          _password.clear();
                        });
                      }
                    },
                    child: const Text('تسجيل الخروج'),
                  ),
                if (_factorId != null)
                  TextButton(
                    onPressed: () async {
                      await signOut(ref);
                      setState(() {
                        _factorId = null;
                        _code.clear();
                      });
                    },
                    child: const Text('الرجوع إلى الدخول'),
                  ),
                const SizedBox(height: 18),
                const Text('نسيت كلمة المرور؟ تواصل مع مشرف المركز',
                    textAlign: TextAlign.center, style: TextStyle(color: Brand.inkMuted)),
                const PrivacyPolicyLink(),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
