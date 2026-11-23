import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app.dart' show mfaPending;
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/identity.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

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
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  /// عامل التحقق بخطوتين الذي ينتظر رمزه (D158 م-ج)؛ null في خطوة كلمة المرور
  String? _factorId;

  @override
  void initState() {
    super.initState();
    // فُتح التطبيق وجلسته تنتظر الرمز: خطوة الرمز مباشرة
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkMfa());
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
    final auth = ref.read(supabaseProvider).auth;
    final me = await ref.read(apiProvider).me();
    if (me['must_change_password'] == true || (me['mfa_required'] == true && me['aal'] != 'aal2')) {
      await auth.signOut();
      setState(() {
        _factorId = null;
        _error = me['must_change_password'] == true
            ? 'يلزم تغيير كلمة المرور أولاً من موقع الأكاديمية، ثم ادخل من التطبيق'
            : 'حسابك يتطلب التحقق بخطوتين؛ فعّله أولاً من موقع الأكاديمية، ثم ادخل من التطبيق';
      });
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
      await ref.read(supabaseProvider).auth.mfa.challengeAndVerify(factorId: _factorId!, code: _code.text.trim());
      await _afterSignIn();
    } on AuthException {
      setState(() => _error = 'الرمز غير صحيح أو منتهٍ، جرّب رمزاً جديداً');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final email = resolveLoginEmail(_id.text, academyDomain);
    if (email == null || _password.text.isEmpty) {
      setState(() => _error = 'اكتب اسم المستخدم أو البريد، وكلمة المرور');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ref.read(supabaseProvider).auth;
    try {
      await auth.signInWithPassword(email: email, password: _password.text);
      // من فعّل التحقق بخطوتين: خطوة الرمز قبل الدخول (D158 م-ج)؛ والتوجيه يبقيه هنا حتى يُدخله
      if (await _checkMfa()) return;
      await _afterSignIn();
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _id.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  /// خطوة كلمة المرور: اسم المستخدم وكلمة المرور
  List<Widget> _credentials() => [
        const Text('اسم المستخدم أو البريد :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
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
              Container(
                width: 84,
                height: 84,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Brand.gold, width: 2)),
                child: const Text('س', style: TextStyle(color: Brand.goldLight, fontSize: 40, fontWeight: FontWeight.w700)),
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
                  label: _factorId != null ? 'تحقق' : 'دخول',
                  icon: Icons.login,
                  busy: _busy,
                  onPressed: _factorId != null ? _verify : _submit,
                ),
                if (_factorId != null)
                  TextButton(
                    onPressed: () async {
                      await ref.read(supabaseProvider).auth.signOut();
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
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
