import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// الشريط السفلي: يومي، طلابي، التقارير، الرسائل (بعدّاد غير المقروء).
/// وعند الفتح: تسجيل الجهاز ونبضته (D135)؛ الجهاز الملغى يُخرج المستخدم ويمحو مفتاحه.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    _checkIn();
  }

  Future<void> _checkIn() async {
    final uid = ref.read(supabaseProvider).auth.currentUser?.id;
    if (uid == null) return;
    try {
      final revoked = await ref.read(deviceProvider).checkIn(uid);
      if (revoked && mounted) {
        await ref.read(deviceProvider).wipe(uid);
        await ref.read(supabaseProvider).auth.signOut();
      }
    } catch (_) {
      // بلا اتصال: النبضة التالية عند الفتح القادم
    }
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final unread = ref.watch(unreadMessagesProvider).value ?? 0;
    const items = [
      (Icons.home_outlined, 'يومي'),
      (Icons.people_outline, 'طلابي'),
      (Icons.description_outlined, 'التقارير'),
      (Icons.chat_outlined, 'الرسائل'),
    ];
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(color: Brand.white, border: Border(top: BorderSide(color: Brand.line))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 68,
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                    child: _NavItem(
                      icon: items[i].$1,
                      label: items[i].$2,
                      active: i == shell.currentIndex,
                      badge: i == 3 ? unread : 0,
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.active, required this.badge});
  final IconData icon;
  final String label;
  final bool active;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final color = active ? Brand.goldText : Brand.inkMuted;
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Stack(clipBehavior: Clip.none, children: [
        Icon(icon, color: active ? Brand.gold : Brand.navy),
        if (badge > 0) Positioned(top: -6, right: -10, child: CountDot(badge)),
      ]),
      const SizedBox(height: 4),
      Text(label, style: TextStyle(color: color, fontSize: 13, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
      const SizedBox(height: 3),
      AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: active ? 22 : 0,
        height: 3,
        decoration: BoxDecoration(color: Brand.gold, borderRadius: BorderRadius.circular(2)),
      ),
    ]);
  }
}
