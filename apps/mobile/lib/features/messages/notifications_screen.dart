import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final _notificationsProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) async => (await ref.watch(apiProvider).notifications()).cast<Map<String, dynamic>>(),
);

/// الإشعارات (الجرس): مجمَّعة «اليوم» و«سابقاً»، وغير المقروء بخلفية ذهبية ناعمة.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _markAll(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(apiProvider).markNotificationsRead();
      ref.invalidate(_notificationsProvider);
      ref.invalidate(unreadNotificationsProvider);
    } catch (e) {
      if (context.mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_notificationsProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'الإشعارات', onBack: () => context.pop()),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(_notificationsProvider)),
            data: (list) {
              if (list.isEmpty) return const AsyncBody.empty('لا إشعارات');
              final now = DateTime.now();
              bool isToday(Map<String, dynamic> n) {
                final t = parseDate(n['created_at'])?.toLocal();
                return t != null && t.year == now.year && t.month == now.month && t.day == now.day;
              }

              final today = list.where(isToday).toList();
              final older = list.where((n) => !isToday(n)).toList();
              return ListView(padding: const EdgeInsets.all(16), children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(onPressed: () => _markAll(context, ref), child: const Text('تعليم الكل كمقروء')),
                ),
                if (today.isNotEmpty) ...[const _Group('اليوم'), for (final n in today) _Row(n)],
                if (older.isNotEmpty) ...[const _Group('سابقاً'), for (final n in older) _Row(n)],
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
        child: Text(text, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      );
}

class _Row extends StatelessWidget {
  const _Row(this.n);
  final Map<String, dynamic> n;

  @override
  Widget build(BuildContext context) {
    final unread = n['read_at'] == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        color: unread ? Brand.goldSoft : Brand.white,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.notifications_none_rounded, color: Brand.navy),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n['title'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
              if ((n['body'] as String?)?.isNotEmpty == true)
                Text(n['body'] as String, style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
          Text(hhmm(n['created_at'] as String?), style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
        ]),
      ),
    );
  }
}
