import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'dart:io';
import '../../core/config.dart';
import '../../core/push_channel.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// «حسابي» (50 §6-9): الاسم والدور والمركز ونسخة التطبيق وتغيير كلمة المرور (D169) والخروج.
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
              // التطبيق للمعلم (D185 (7)): عضويات المعلم وحدها
              final memberships = ((m['memberships'] as List?) ?? const []).whereType<Map>().where((x) => x['role'] == 'teacher').toList();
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
                if(Platform.isAndroid)const _DiagnosticChoice(),
                const SizedBox(height: 8),
                OutlineBtn(
                  label: 'تغيير كلمة المرور',
                  icon: Icons.lock_reset,
                  onPressed: () => context.push('/account/password'),
                ),
                const SizedBox(height: 12),
                OutlineBtn(
                  label: 'تسجيل الخروج',
                  icon: Icons.logout,
                  onPressed: () => confirmSignOut(context, ref),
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

/// الخروج من الجهاز (07 §6): يُرسل الطابور أولاً، وما لم يُرسل يبقى محفوظاً ومقفلاً
Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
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
}

class _DiagnosticChoice extends StatefulWidget {
  const _DiagnosticChoice();
  @override
  State<_DiagnosticChoice> createState()=>_DiagnosticChoiceState();
}

class _DiagnosticChoiceState extends State<_DiagnosticChoice>{
  bool? enabled;
  bool busy=false;
  @override
  void initState(){ super.initState();update(null); }
  Future<void> update(bool? value) async {
    busy=true;
    try{
      final result=await pushChannel.invokeMethod<bool>('diagnostics',value);
      if(mounted)setState(()=>enabled=result);
    }catch(_){
      if(mounted && value!=null)showToast(context,'تعذّر تغيير إعداد التقارير',error:true);
    }finally{busy=false;}
  }
  @override
  Widget build(BuildContext context)=>enabled==null?const SizedBox.shrink():SwitchListTile(
    title:const Text('تقارير أعطال أندرويد والأداء'),
    subtitle:const Text('السماح بإرسال تقارير التشخيص إلى Firebase لكل حساب على هذا الجهاز. قد يسري الإيقاف عند إعادة تشغيل التطبيق.'),
    value:enabled!,onChanged:(v){if(!busy)update(v);});
}
