import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/push_channel.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// الإشعارات (الجرس): مجمَّعة «اليوم» و«سابقاً»، وغير المقروء بخلفية ذهبية ناعمة.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _markAll(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(apiProvider).markNotificationsRead();
      await dismissNotifications();
      if (context.mounted) refreshNotifications(ref);
    } catch (e) {
      if (context.mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(notificationsProvider);
    final unread = ref.watch(unreadNotificationsProvider).value;
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'الإشعارات', onBack: () => context.pop()),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => refreshNotifications(ref)),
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
                if ((unread ?? 0) > 0 || list.any((n) => n['read_at'] == null)) Align(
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

class _Row extends ConsumerStatefulWidget {
  _Row(this.n) : super(key: ValueKey(n['id']));
  final Map<String, dynamic> n;

  @override
  ConsumerState<_Row> createState() => _RowState();
}

class _RowState extends ConsumerState<_Row> {
  bool _opening = false;

  @override
  Widget build(BuildContext context) {
    final n = widget.n;
    final unread = n['read_at'] == null;
    final destination = notificationDestination(n);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        onTap: !unread && destination == null ? null : () async {
          if (_opening) return;
          _opening = true;
          final uid = ref.read(currentUidProvider);
          try {
            if (unread) {
              await ref.read(apiProvider).markNotificationRead(n['id'] as String);
              await dismissNotifications(n['id'] as String);
              if (!context.mounted || ref.read(currentUidProvider) != uid) return;
              refreshNotifications(ref);
            }
            if (destination != null && context.mounted) await context.push<void>(destination);
          } catch (e) {
            if (context.mounted) showToast(context, ApiError.from(e).message, error: true);
          } finally {
            _opening = false;
          }
        },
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

/// Only destinations implemented by the mobile router are opened.
String? notificationDestination(Map<String, dynamic> item) {
  final id = item['entity_id'];
  if (item['kind'] == 'message' && item['entity_type'] == 'conversation' &&
      id is String && RegExp(r'^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$').hasMatch(id)) {
    return '/conversation/$id';
  }
  return notificationRoute(item['link'] as String?);
}

String? notificationRoute(String? link) {
  if (link == null) return null;
  final uri = Uri.tryParse(link);
  if (uri == null || uri.hasScheme || uri.hasAuthority || !link.startsWith('/')) return null;
  final parts = uri.pathSegments;
  if (parts.isEmpty) return null;
  if (parts.first == 'correspondence') return parts.length == 1 ? '/messages' : '/letters';
  if (parts.length == 1 && const ['requests', 'course-requests', 'exams', 'students', 'messages', 'letters'].contains(parts.first)) return uri.path;
  // spec/141: إشعارات التقرير الشهري تفتح التقرير نفسه
  if (parts.length == 3 && parts[0] == 'reports' && parts[1] == 'monthly' && RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(parts.last)) {
    return '/report/${parts.last}';
  }
  if (parts.length == 2 && parts[0] == 'reports' && parts[1] == 'monthly') return '/reports';
  if (parts.length != 2 || !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(parts.last)) return null;
  const routes = {'requests': 'requests', 'course-requests': 'course-requests', 'circles': 'circle', 'students': 'student', 'exams': 'exam', 'letters': 'letters'};
  final route = routes[parts.first];
  return route == null ? null : '/$route/${parts.last}';
}
