import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final _conversationsProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) async => (await ref.watch(apiProvider).conversations()).cast<Map<String, dynamic>>(),
);

/// قائمة المحادثات (list_conversations). شاشة المحادثة والإرسال لاحقاً (50 §حالة التنفيذ).
class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_conversationsProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'الرسائل', onAccount: () => context.push('/account'), onBell: () => context.push('/notifications'), bellCount: ref.watch(unreadNotificationsProvider).value ?? 0),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(_conversationsProvider)),
            data: (list) => RefreshIndicator(
              color: Brand.gold,
              onRefresh: () async {
                ref.invalidate(unreadMessagesProvider);
                return ref.refresh(_conversationsProvider.future);
              },
              child: ListView(padding: const EdgeInsets.all(16), children: [
                const SectionHeading(kicker: 'تواصل الأكاديمية', title: 'المحادثات'),
                const SizedBox(height: 12),
                if (list.isEmpty) const AsyncBody.empty('لا محادثات بعد'),
                for (final c in list)
                  _ConversationRow(c, onReturn: () {
                    ref.invalidate(_conversationsProvider);
                    ref.invalidate(unreadMessagesProvider);
                  }),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow(this.c, {required this.onReturn});
  final Map<String, dynamic> c;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final title = (c['subject'] as String?)?.trim().isNotEmpty == true ? c['subject'] as String : _participants(c);
    final unread = (c['unread'] as num?)?.toInt() ?? 0;
    final at = parseDate(c['last_message_at'])?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        color: unread > 0 ? Brand.goldSoft : null,
        onTap: () async {
          await context.push('/conversation/${c['id']}');
          onReturn();
        },
        child: Row(children: [
          Initials(title),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(c['last_body'] as String? ?? '',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (at != null) Text(_when(at), style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
            const SizedBox(height: 4),
            if (unread > 0)
              Container(width: 10, height: 10, decoration: const BoxDecoration(color: Brand.gold, shape: BoxShape.circle)),
          ]),
        ]),
      ),
    );
  }

  static String _participants(Map<String, dynamic> c) {
    final p = c['participants'];
    if (p is List && p.isNotEmpty) {
      return p.map((x) => x is Map ? (x['full_name'] ?? x['name'] ?? '') : '$x').where((x) => '$x'.isNotEmpty).join('، ');
    }
    return 'محادثة';
  }

  static String _when(DateTime t) {
    final now = DateTime.now();
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    return '${t.day}/${t.month}';
  }
}
