import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../shell/top_bar.dart';

final conversationsProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) async => (await ref.watch(apiProvider).conversations()).cast<Map<String, dynamic>>(),
);

/// «المراسلات» بتصميم Figma الثاني (D158 م-ج، ت-5): المحادثات الداخلية بتبويبين؛ «الواردة» كل المحادثات كما كانت
/// (غير المقروء أولاً، فلا تختفي محادثة بردّك عليها)، و«المرسلة» ما آخر رسالة فيه منك. و«رسالة جديدة» لمن يحق لك مراسلته (الخادم يحدده). والكتب الرسمية في «الأرشيف».
class MessagesScreen extends ConsumerStatefulWidget {
  const MessagesScreen({super.key});

  @override
  ConsumerState<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends ConsumerState<MessagesScreen> {
  bool _sent = false;

  void _refresh() {
    ref.invalidate(conversationsProvider);
    ref.invalidate(unreadMessagesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(conversationsProvider);
    final me = ((ref.watch(meProvider).value?['profile'] as Map?)?['full_name'] as String?)?.trim();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: const Text('المراسلات', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/messages/new');
          _refresh();
        },
        backgroundColor: Brand.gold,
        foregroundColor: Brand.navy,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('رسالة جديدة', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(conversationsProvider)),
        data: (all) {
          bool mine(Map<String, dynamic> c) => me != null && (c['last_sender'] as String?)?.trim() == me;
          // الواردة: الكل، وغير المقروء أولاً (والترتيب الزمني داخل كل منهما كما يرجعه الخادم)
          final list = _sent
              ? all.where(mine).toList()
              : [...all.where((c) => ((c['unread'] as num?) ?? 0) > 0), ...all.where((c) => ((c['unread'] as num?) ?? 0) == 0)];
          return RefreshIndicator(
            color: Brand.gold,
            onRefresh: () async {
              ref.invalidate(unreadMessagesProvider);
              return ref.refresh(conversationsProvider.future);
            },
            child: ListView(padding: const EdgeInsets.fromLTRB(17, 18, 17, 96), children: [
              const PageTitle(kicker: 'التواصل', title: 'المراسلات', description: 'تابع رسائل المركز وزملائك'),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  for (final (s, label) in [(false, 'الواردة'), (true, 'المرسلة')])
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() => _sent = s),
                        borderRadius: BorderRadius.circular(11),
                        child: Container(
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: _sent == s ? Brand.white : null, borderRadius: BorderRadius.circular(11)),
                          child: Text(label, style: TextStyle(color: _sent == s ? Brand.navy : Brand.inkMuted, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 14),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: AsyncBody.empty(_sent ? 'لا رسائل مرسلة\nستظهر رسائلك هنا بعد إرسالها' : 'لا رسائل واردة'),
                ),
              for (final c in list) _ConversationRow(c, onReturn: _refresh),
            ]),
          );
        },
      ),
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
    final sender = c['last_sender'] as String?;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        onTap: () async {
          await context.push('/conversation/${c['id']}');
          onReturn();
        },
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const IconTile(Icons.chat_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Brand.navy, fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w700)),
              const SizedBox(height: 2),
              Text(c['last_body'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.ink, fontSize: 13)),
              const SizedBox(height: 4),
              Text([?sender, if (at != null) _when(at)].join(' · '), style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
            ]),
          ),
          if (unread > 0) ...[
            const SizedBox(width: 8),
            Container(width: 10, height: 10, margin: const EdgeInsets.only(top: 6), decoration: const BoxDecoration(color: Brand.gold, shape: BoxShape.circle)),
          ],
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
