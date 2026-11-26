import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart' show CountDot;

/// الشريط العلوي لشاشات الشريط السفلي (تصميم Figma الثاني، D158): الشعار واسم الشاشة، والجرس بنقطة،
/// وحرف المعلم الذي يفتح «إجراء سريع».
class TopBar extends ConsumerWidget implements PreferredSizeWidget {
  const TopBar({super.key, required this.subtitle});
  final String subtitle;

  @override
  Size get preferredSize => const Size.fromHeight(76);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadMsgs = ref.watch(unreadMessagesProvider).value ?? 0;
    final bell =ref.watch(unreadNotificationsProvider).value ?? 0;
    final name = ((ref.watch(meProvider).value?['profile'] as Map?)?['full_name'] as String?)?.trim() ?? '';
    return Container(
      padding: EdgeInsetsDirectional.fromSTEB(18, MediaQuery.paddingOf(context).top + 12, 18, 12),
      decoration: const BoxDecoration(color: Brand.white, border: Border(bottom: BorderSide(color: Brand.line))),
      child: Row(children: [
        // شعار الأكاديمية بدل أيقونة الكتاب (D185)
        Container(
          width: 44,
          height: 44,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: Brand.white,
            shape: BoxShape.circle,
            border: Border.all(color: Brand.gold, width: 1.5),
            boxShadow: [BoxShadow(color: Brand.navy.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 7))],
          ),
          child: ClipOval(child: Image.asset('assets/logo-224.webp', fit: BoxFit.contain)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('سفراء القرآن', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 16)),
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
          ]),
        ),
        _Round(
          label: 'المراسلات',
          onTap: () => context.push('/messages'),
          child: Stack(clipBehavior: Clip.none, children: [
            const Icon(Icons.chat_outlined, color: Brand.navy, size: 20),
            if (unreadMsgs > 0) Positioned(top: -8, right: -10, child: CountDot(unreadMsgs)),
          ]),
        ),
        const SizedBox(width: 8),
        _Round(
          label: 'الإشعارات',
          onTap: () => context.push('/notifications'),
          child: Stack(clipBehavior: Clip.none, children: [
            const Icon(Icons.notifications_none_rounded, color: Brand.navy, size: 21),
            if (bell > 0)
              Positioned(
                top: -1,
                right: -1,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: Brand.gold, shape: BoxShape.circle, border: Border.all(color: Brand.white, width: 2)),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 8),
        Semantics(
          button: true,
          label: 'إجراء سريع',
          child: InkWell(
            onTap: () => showQuickSheet(context),
            customBorder: const CircleBorder(),
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Brand.gold, shape: BoxShape.circle),
              child: Text(name.isEmpty ? 'س' : name.characters.first,
                  style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 17)),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.child, required this.label, required this.onTap});
  final Widget child;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Brand.paper, shape: BoxShape.circle, border: Border.all(color: Brand.line)),
            child: child,
          ),
        ),
      );
}

/// «إجراء سريع»: ماذا تريد أن تنجز؟ (تسجيل حفظ طالب، الطلاب، إرسال رسالة، عرض تقرير)
void showQuickSheet(BuildContext context) {
  final router = GoRouter.of(context);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Brand.white,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (sheet) {
      void go(String path, {bool push = false}) {
        Navigator.pop(sheet);
        push ? router.push(path) : router.go(path);
      }

      final items = <(IconData, String, VoidCallback)>[
        (Icons.menu_book_outlined, 'تسجيل حفظ طالب', () => go('/students')),
        (Icons.person_add_alt_outlined, 'إضافة طالب', () => go('/student/new', push: true)),
        (Icons.chat_outlined, 'إرسال رسالة', () => go('/messages', push: true)),
        (Icons.bar_chart_rounded, 'عرض تقرير', () => go('/reports', push: true)),
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('إجراء سريع', style: TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('ماذا تريد أن تنجز؟', style: TextStyle(color: Brand.navy, fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 18),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.7,
            children: [
              for (final (icon, label, onTap) in items)
                InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(16), border: Border.all(color: Brand.line)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Icon(icon, color: Brand.goldText),
                      Text(label, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
            ],
          ),
        ]),
      );
    },
  );
}

/// عنوان الصفحة في التصميم: سطر ذهبي صغير، ثم العنوان (بلا نص وصفي تحته، D185)
class PageTitle extends StatelessWidget {
  const PageTitle({super.key, required this.kicker, required this.title});
  final String kicker;
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(3, 8, 3, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(kicker, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 4),
          Text(title, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 25)),
        ]),
      );
}

/// بطاقة بيضاء بظل خفيف كما في التصميم
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        // الظل على الغلاف الخارجي والبطاقة بيضاء مصمتة: ظلٌّ داخل حاوية بلا لون يرمّد البطاقة
        decoration: BoxDecoration(
          color: Brand.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: Brand.navy.withValues(alpha: 0.06), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

/// أيقونة في مربع ملوّن (stat-icon): كحلي فاتح أو ذهبي ناعم
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.gold = false, this.size = 38});
  final IconData icon;
  final bool gold;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: gold ? Brand.goldSoft : Brand.navyLight, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, size: size * 0.53, color: gold ? Brand.goldText : Brand.navy),
      );
}

/// شريط التقدم الذهبي بسماكة التصميم
class GoldTrack extends StatelessWidget {
  const GoldTrack(this.ratio, {super.key, this.height = 8});
  final double ratio;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: SizedBox(
          height: height,
          child: Stack(children: [
            Container(color: Brand.navyLight),
            FractionallySizedBox(
              widthFactor: ratio.clamp(0, 1).toDouble(),
              child: Container(decoration: const BoxDecoration(gradient: Brand.goldGradient)),
            ),
          ]),
        ),
      );
}
