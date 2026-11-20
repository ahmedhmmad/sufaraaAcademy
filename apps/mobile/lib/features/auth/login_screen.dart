import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  bool _busy = false;
  bool _hidden = true;
  String? _error;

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
      final me = await ref.read(apiProvider).me();
      // تغيير الكلمة الإلزامي والتحقق بخطوتين: على الويب حتى تُبنى شاشتاهما (50 §حالة التنفيذ)
      if (me['must_change_password'] == true || (me['mfa_required'] == true && me['aal'] != 'aal2')) {
        await auth.signOut();
        setState(() => _error = me['must_change_password'] == true
            ? 'يلزم تغيير كلمة المرور أولاً من موقع الأكاديمية، ثم ادخل من التطبيق'
            : 'حسابك يتطلب التحقق بخطوتين؛ ادخل من موقع الأكاديمية حالياً');
      }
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
    super.dispose();
  }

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
                PrimaryButton(label: 'دخول', icon: Icons.login, busy: _busy, onPressed: _submit),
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
