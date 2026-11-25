import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// تغيير كلمة المرور اختيارياً من «حسابي» (D169): مسار الويب نفسه `POST /api/v1/me/password`.
/// الخادم يتحقق من الحالية ويُبقي هذه الجلسة ويُخرج الأجهزة الأخرى، فلا إعادة دخول هنا.
class PasswordScreen extends ConsumerStatefulWidget {
  const PasswordScreen({super.key});

  @override
  ConsumerState<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends ConsumerState<PasswordScreen> {
  final _current = TextEditingController();
  final _newPass = TextEditingController();
  final _confirm = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _newPass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_current.text.isEmpty) return setState(() => _error = 'اكتب كلمة المرور الحالية');
    if (_newPass.text.length < 8) return setState(() => _error = 'كلمة المرور الجديدة 8 أحرف على الأقل');
    if (_newPass.text != _confirm.text) return setState(() => _error = 'كلمتا المرور غير متطابقتين');
    if (_newPass.text == _current.text) return setState(() => _error = 'اختر كلمة مرور مختلفة عن الحالية');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).changePassword(_current.text, _newPass.text);
      if (!mounted) return;
      showToast(context, 'غُيّرت كلمة المرور، وخرجت أجهزتك الأخرى من الحساب');
      context.pop();
    } catch (e) {
      final err = ApiError.from(e);
      final msg = switch (err.reason) {
        'wrong_current_password' => 'كلمة المرور الحالية غير صحيحة',
        'same_password' => 'اختر كلمة مرور مختلفة عن الحالية',
        'default_password' => 'هذه كلمة المرور الافتراضية؛ اختر كلمة خاصة بك',
        _ => err.code == 'validation_failed' ? 'كلمة المرور الجديدة ضعيفة أو شائعة؛ اختر كلمة أقوى' : err.message,
      };
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, TextEditingController c, {bool last = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          TextField(
            controller: c,
            obscureText: _hidden,
            textDirection: TextDirection.ltr,
            textInputAction: last ? TextInputAction.done : TextInputAction.next,
            onSubmitted: last ? (_) => _save() : null,
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'تغيير كلمة المرور', onBack: () => context.pop()),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            CardBox(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('اختر كلمة جديدة (8 أحرف على الأقل). تبقى داخلاً على هذا الجهاز، وتخرج من أي جهاز آخر.',
                    style: TextStyle(color: Brand.inkMuted)),
                const SizedBox(height: 16),
                _field('كلمة المرور الحالية', _current),
                _field('كلمة المرور الجديدة', _newPass),
                _field('أعد كتابتها', _confirm, last: true),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: Brand.inkMuted),
                    label: Text(_hidden ? 'إظهار الكلمات' : 'إخفاء الكلمات', style: const TextStyle(color: Brand.inkMuted)),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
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
                const SizedBox(height: 18),
                PrimaryButton(label: 'حفظ كلمة المرور', icon: Icons.lock_reset, busy: _busy, onPressed: _save),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
