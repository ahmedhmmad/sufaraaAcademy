import 'package:flutter/material.dart';

import '../../theme/brand.dart';
import '../../widgets/common.dart';

enum SystemState { loading, offline, updateRequired, maintenance }

/// حالات النظام لشاشة كاملة (50 §6-10).
class SystemScreen extends StatelessWidget {
  const SystemScreen({super.key, required this.state, required this.onRetry});
  final SystemState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (icon, title, body) = switch (state) {
      SystemState.loading => (null, '', ''),
      SystemState.offline => (Icons.cloud_off_outlined, 'لا اتصال بالإنترنت', 'تحقق من الاتصال ثم أعد المحاولة.'),
      SystemState.updateRequired =>
        (Icons.system_update_outlined, 'يلزم تحديث التطبيق', 'هذه النسخة لم تعد مدعومة. حدّث التطبيق من المتجر للمتابعة.'),
      SystemState.maintenance => (Icons.build_outlined, 'النظام في صيانة', 'نعود قريباً بإذن الله.'),
    };
    return Scaffold(
      backgroundColor: Brand.paper,
      body: Column(children: [
        const AppHeader(title: 'سفراء القرآن'),
        Expanded(
          child: icon == null
              ? const Center(child: CircularProgressIndicator())
              : Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(icon, size: 52, color: Brand.navy),
                    const SizedBox(height: 16),
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(body, textAlign: TextAlign.center, style: const TextStyle(color: Brand.inkMuted)),
                    const SizedBox(height: 24),
                    if (state != SystemState.updateRequired)
                      OutlineBtn(label: 'إعادة المحاولة', icon: Icons.refresh, onPressed: onRetry),
                  ]),
                ),
        ),
      ]),
    );
  }
}
