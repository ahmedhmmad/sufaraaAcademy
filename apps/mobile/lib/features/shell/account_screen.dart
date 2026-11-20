import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// «حسابي» (50 §6-9): الاسم والدور والمركز ونسخة التطبيق والخروج. تغيير كلمة المرور من موقع الأكاديمية حالياً.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  static const _roles = {
    'teacher': 'معلم',
    'center_supervisor': 'مشرف مركز',
    'staff': 'موظف',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'حسابي', onBack: () => context.pop()),
        Expanded(
          child: me.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(meProvider)),
            data: (m) {
              final p = m['profile'] as Map<String, dynamic>? ?? const {};
              final memberships = ((m['memberships'] as List?) ?? const []).whereType<Map>().toList();
              return ListView(padding: const EdgeInsets.all(16), children: [
                CardBox(
                  child: Row(children: [
                    Initials(p['full_name'] as String? ?? '', size: 56, gold: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p['full_name'] as String? ?? '', style: Theme.of(context).textTheme.titleMedium),
                        if (p['username'] != null)
                          Text('${p['username']}', textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.inkMuted)),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                for (final ms in memberships)
                  _Field(label: 'الدور', value: _roles[ms['role']] ?? '${ms['role']}'),
                _Field(label: 'نسخة التطبيق', value: appVersion),
                const SizedBox(height: 8),
                const Text('لتغيير كلمة المرور ادخل إلى موقع الأكاديمية، أو تواصل مع مشرف المركز.',
                    style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
                const SizedBox(height: 24),
                OutlineBtn(
                  label: 'تسجيل الخروج',
                  icon: Icons.logout,
                  onPressed: () async {
                    // عمليات لم تُرسل: نحاول إرسالها أولاً، ولا يُحذف شيء بالخروج (07 §6)
                    await ref.read(syncProvider.notifier).syncNow();
                    if (!context.mounted) return;
                    final queued = ref.read(syncProvider).queued;
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('تسجيل الخروج'),
                        content: Text(queued == 0
                            ? 'هل تريد الخروج من التطبيق على هذا الجهاز؟'
                            : 'لديك $queued عمليات لم تُرسل بعد لعدم الاتصال. إن خرجت تبقى محفوظة ومقفلة على هذا الجهاز، '
                                'وتُرسل عندما تدخل من جديد. الأفضل أن تتصل بالإنترنت وترسلها قبل الخروج.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('البقاء')),
                          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(queued == 0 ? 'خروج' : 'الخروج مع الاحتفاظ بها')),
                        ],
                      ),
                    );
                    if (ok == true) await signOut(ref);
                  },
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: CardBox(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
            const SizedBox(width: 8),
            Expanded(child: Text(value, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
          ]),
        ),
      );
}
