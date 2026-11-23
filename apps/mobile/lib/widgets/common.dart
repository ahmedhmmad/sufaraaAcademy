import 'package:flutter/material.dart';

import '../core/errors.dart';
import '../theme/brand.dart';

// مكوّنات مشتركة منقولة من تصميم Figma Make (docs/design/teacher-app-figma/App.tsx و index.css).

/// ترويسة الشاشة: كحلي عميق، وعلامة «س» أو زر رجوع، وجرس الإشعارات بعدّاد.
class AppHeader extends StatelessWidget {
  const AppHeader({super.key, required this.title, this.onBack, this.onBell, this.onAccount, this.bellCount = 0, this.bottom});

  final String title;
  final VoidCallback? onBack;

  /// الضغط على علامة «س» يفتح «حسابي»
  final VoidCallback? onAccount;
  final VoidCallback? onBell;
  final int bellCount;

  /// مساحة إضافية أسفل الترويسة تتراكب عليها البطاقة الأولى (كما في «يومي»).
  final double? bottom;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      color: Brand.navyDeep,
      padding: EdgeInsetsDirectional.fromSTEB(20, top + 14, 20, 18 + (bottom ?? 0)),
      child: Row(
        children: [
          if (onBack != null)
            _HeaderButton(icon: Icons.arrow_forward, label: 'رجوع', onTap: onBack!)
          else
            Semantics(
              button: onAccount != null,
              label: 'حسابي',
              child: InkWell(
                onTap: onAccount,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 50,
                  height: 50,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Brand.gold, width: 1.5)),
                  child: const Text('س', style: TextStyle(color: Brand.goldLight, fontSize: 24, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(onBack != null ? 'أكاديمية سفراء القرآن' : 'مرحباً بك',
                    style: const TextStyle(color: Brand.line, fontSize: 13)),
                Text(title,
                    style: const TextStyle(color: Brand.white, fontSize: 22, fontWeight: FontWeight.w700, height: 1.3)),
              ],
            ),
          ),
          if (onBell != null)
            Stack(
              clipBehavior: Clip.none,
              children: [
                _HeaderButton(icon: Icons.notifications_none_rounded, label: 'الإشعارات', onTap: onBell!),
                if (bellCount > 0) Positioned(top: -6, left: -6, child: CountDot(bellCount)),
              ],
            ),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Brand.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Brand.white.withValues(alpha: 0.12)),
            ),
            child: Icon(icon, color: Brand.white),
          ),
        ),
      );
}

/// عدّاد ذهبي صغير (الجرس والرسائل).
class CountDot extends StatelessWidget {
  const CountDot(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 20),
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Brand.gold,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Brand.navyDeep, width: 1.5),
        ),
        child: Text(count > 99 ? '99+' : '$count',
            style: const TextStyle(color: Brand.navyDeep, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

/// الشارة الوحيدة لنوع الحلقة (D106): التحفيظ ذهبي فاتح بأيقونة المصحف، والدورة كحلي فاتح بأيقونة اللوح.
class KindTag extends StatelessWidget {
  const KindTag(this.type, {super.key});
  final String type;

  bool get isHifz => type != 'course';

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: isHifz ? Brand.goldSoft : Brand.navyLight, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(isHifz ? Icons.menu_book_outlined : Icons.co_present_outlined,
              size: 15, color: isHifz ? Brand.goldText : Brand.navy),
          const SizedBox(width: 5),
          Text(isHifz ? 'حلقة تحفيظ' : 'دورة',
              style: TextStyle(fontSize: 13, color: isHifz ? Brand.goldText : Brand.navy, fontWeight: FontWeight.w500)),
        ]),
      );
}

/// لون شريط حافة البطاقة بحسب النوع (kindStripe في الويب).
Color kindStripe(String type) => type == 'course' ? Brand.navy : Brand.gold;

/// زر الإجراء الرئيسي بالتدرج الذهبي (واحد في كل شاشة).
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.icon = Icons.check, this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final IconData icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: Brand.goldGradient,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Brand.goldDark.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              height: 56,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (busy)
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.navy))
                else
                  Icon(icon, color: Brand.navy),
                const SizedBox(width: 10),
                // يصغر النص ولا يفيض على الشاشات الضيقة
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, style: const TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// زر ثانوي بحد كحلي.
class OutlineBtn extends StatelessWidget {
  const OutlineBtn({super.key, required this.label, required this.onPressed, this.icon, this.height = 48});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 18),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          style: OutlinedButton.styleFrom(
            foregroundColor: Brand.navy,
            side: const BorderSide(color: Brand.navy),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      );
}

/// بطاقة بيضاء بحد خفيف، واختيارياً شريط لون على حافتها اليمنى (بداية السطر في RTL).
class CardBox extends StatelessWidget {
  const CardBox({super.key, required this.child, this.stripe, this.onTap, this.padding = const EdgeInsets.all(16), this.color});
  final Widget child;
  final Color? stripe;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color ?? Brand.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: stripe == null
                ? null
                : BoxDecoration(border: BorderDirectional(start: BorderSide(color: stripe!, width: 4))),
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// عنوان قسم: سطر صغير ذهبي داكن فوق عنوان كحلي، وعنصر على الطرف.
class SectionHeading extends StatelessWidget {
  const SectionHeading({super.key, required this.kicker, required this.title, this.trailing});
  final String kicker;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(kicker, style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w500)),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ]),
          ),
          ?trailing,
        ],
      );
}

/// شارة عدّ رمادية-كحلية خفيفة («3 حلقات»).
class CountBadge extends StatelessWidget {
  const CountBadge(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: const TextStyle(color: Brand.navy, fontSize: 13, fontWeight: FontWeight.w500)),
      );
}

/// دائرة بالحرفين الأولين من الاسم.
class Initials extends StatelessWidget {
  const Initials(this.name, {super.key, this.size = 44, this.gold = false});
  final String name;
  final double size;
  final bool gold;

  static String of(String name) =>
      name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w.characters.first).join();

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: gold ? Brand.goldSoft : Brand.navy, shape: BoxShape.circle),
        child: Text(of(name),
            style: TextStyle(color: gold ? Brand.goldText : Brand.white, fontWeight: FontWeight.w700, fontSize: size * 0.36)),
      );
}

/// شريط تقدم ذهبي رفيع.
class GoldProgress extends StatelessWidget {
  const GoldProgress(this.value, {super.key});
  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 6),
      );
}

/// حالة تحميل أو خطأ أو فراغ لشاشة كاملة.
class AsyncBody extends StatelessWidget {
  const AsyncBody.loading({super.key}) : error = null, onRetry = null, empty = null;
  const AsyncBody.error(this.error, {super.key, this.onRetry}) : empty = null;
  const AsyncBody.empty(this.empty, {super.key}) : error = null, onRetry = null;

  final Object? error;
  final VoidCallback? onRetry;
  final String? empty;

  @override
  Widget build(BuildContext context) {
    if (empty != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(empty!, textAlign: TextAlign.center, style: const TextStyle(color: Brand.inkMuted, fontSize: 15)),
        ),
      );
    }
    if (error == null) return const Center(child: CircularProgressIndicator());
    final e = ApiError.from(error!);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(e.code == 'network' ? Icons.cloud_off_outlined : Icons.error_outline,
              size: 40, color: e.code == 'network' ? Brand.navy : StatusColors.bad.fg),
          const SizedBox(height: 12),
          Text(e.message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            OutlineBtn(label: 'إعادة المحاولة', icon: Icons.refresh, onPressed: onRetry),
          ],
        ]),
      ),
    );
  }
}

/// رسالة قصيرة أسفل الشاشة (نجاح أو خطأ).
void showToast(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      backgroundColor: error ? StatusColors.bad.fg : Brand.navy,
      content: Row(children: [
        Icon(error ? Icons.error_outline : Icons.check_circle_outline, color: Brand.white),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(color: Brand.white))),
      ]),
    ));
}

/// التاريخ للعرض: «الأربعاء، 19 نوفمبر».
String arabicDay(DateTime d) {
  const days = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
  const months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  return '${days[d.weekday - 1]}، ${d.day} ${months[d.month - 1]}';
}

String arabicMonth(DateTime d) {
  const months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  return '${months[d.month - 1]} ${d.year}';
}

/// «08:12» من طابع زمني ISO بالتوقيت المحلي.
String hhmm(String? iso) {
  final t = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (t == null) return '';
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

DateTime? parseDate(Object? s) => s is String ? DateTime.tryParse(s) : null;

/// «بانتظار الإرسال»: حُفظ على الجهاز ولم يطبّقه الخادم بعد (F2).
class PendingTag extends StatelessWidget {
  const PendingTag({super.key, this.label = 'بانتظار الإرسال'});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cloud_upload_outlined, size: 14, color: StatusColors.warn.fg),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: StatusColors.warn.fg, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}
