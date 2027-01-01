import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart' show passwordChangePending;
import '../../core/identity.dart';
import '../../core/android_push.dart';
import '../../core/mobile_health.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import 'sync_screen.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// الشريط السفلي (تصميم Figma الثاني، D158؛ الترتيب D185): الرئيسية، الطلاب، الأرشيف، المزيد.
/// وعند الفتح: تسجيل الجهاز ونبضته (D135)؛ الجهاز الملغى يُخرج المستخدم ويمحو مفتاحه.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  late final _push = AndroidPush(ref, () => context);
  /// التطبيق مفتوح عند 4:00 فجراً: ينتقل إلى يوم الرصد الجديد
  Timer? _dayTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dayTimer = Timer.periodic(const Duration(minutes: 1), (_) => ref.read(recordingDayProvider.notifier).check());
    // عند الفتح: تسجيل الجهاز ونبضته، ثم إرسال الطابور وتحديث اللقطة (F2). بلا اتصال: يعمل من آخر لقطة.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      MobileHealth.sample('boot',MobileHealth.boot);
      _push.start();
      ref.read(syncProvider.notifier).syncNow(force: true);
      // حساب أُعيد تعيين كلمته والجلسة مفتوحة: يُوجَّه لتغييرها بدل شاشات بلا صلاحية
      ref.read(meProvider.future).then((me) {
        if (mustChangePassword(me)) passwordChangePending.value = true;
      }, onError: (_) {});
    });
  }

  @override
  void dispose() {
    _dayTimer?.cancel();
    _push.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(recordingDayProvider.notifier).check();
      refreshNotifications(ref);
      _push.connect();
      ref.read(syncProvider.notifier).syncNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    const items = [
      (Icons.home_outlined, 'الرئيسية'),
      (Icons.people_outline, 'الطلاب'),
      (Icons.inventory_2_outlined, 'الأرشيف'),
      (Icons.menu, 'المزيد'),
    ];
    return Scaffold(
      body: shell,
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        const SyncBanner(),
        DecoratedBox(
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
                      badge: 0,
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
      ]),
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
