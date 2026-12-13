import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'messages_screen.dart';
import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/push_channel.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final conversationProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, id) async {
    final uid = ref.watch(currentUidProvider);
    final conversation = await ref.watch(apiProvider).conversation(id);
    if (uid != null && conversation['id'] == id) {
      final ids = (conversation['notification_ids'] as List?)?.whereType<String>().toList() ?? <String>[];
      await dismissConversationAlerts(ids);
    }
    if (ref.mounted) {
      ref.invalidate(notificationsProvider);
      ref.invalidate(unreadNotificationsProvider);
      ref.invalidate(unreadMessagesProvider);
      ref.invalidate(conversationsProvider);
    }
    return conversation;
  },
);

/// المحادثة (get_conversation يعلّمها مقروءة) والإرسال (send_message). فقاعاتي كحلية يميناً، والطرف الآخر بيضاء يساراً.
class ConversationScreen extends ConsumerStatefulWidget {
  const ConversationScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  final _body = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _body.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      await ref.read(apiProvider).sendMessage(widget.id, text);
      _body.clear();
      ref.invalidate(conversationProvider(widget.id));
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(conversationProvider(widget.id));
    final me = ref.watch(supabaseProvider).auth.currentUser?.id;
    final title = data.value == null ? 'المحادثة' : _title(data.value!, me);
    return PopScope(
      onPopInvokedWithResult: (_, _) => ref.invalidate(unreadMessagesProvider),
      child: Scaffold(
        body: Column(children: [
          AppHeader(title: title, onBack: () => context.pop()),
          Expanded(
            child: data.when(
              loading: () => const AsyncBody.loading(),
              error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(conversationProvider(widget.id))),
              data: (c) {
                final messages = ((c['messages'] as List?) ?? const []).cast<Map<String, dynamic>>();
                if (messages.isEmpty) return const AsyncBody.empty('لا رسائل بعد');
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (_, i) {
                    final m = messages[messages.length - 1 - i];
                    return _Bubble(message: m, mine: m['sender_id'] == me);
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: const BoxDecoration(color: Brand.white, border: Border(top: BorderSide(color: Brand.line))),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _body,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 4000,
                    decoration: const InputDecoration(hintText: 'اكتب رسالة...', counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'إرسال',
                  style: IconButton.styleFrom(backgroundColor: Brand.navy, minimumSize: const Size(48, 48)),
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Brand.white))
                      : const Icon(Icons.send, color: Brand.white, textDirection: TextDirection.ltr),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  static String _title(Map<String, dynamic> c, String? me) {
    final subject = (c['subject'] as String?)?.trim();
    if (subject != null && subject.isNotEmpty) return subject;
    final others = ((c['participants'] as List?) ?? const [])
        .whereType<Map>()
        .where((p) => p['id'] != me)
        .map((p) => p['name'] ?? '')
        .where((n) => '$n'.isNotEmpty)
        .join('، ');
    return others.isEmpty ? 'المحادثة' : others;
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine});
  final Map<String, dynamic> message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    return Align(
      // RTL: البداية يمين، فرسائلي في البداية
      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: mine ? Brand.navy : Brand.white,
            border: mine ? null : Border.all(color: Brand.line),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!mine && message['sender'] is String)
              Text(message['sender'] as String,
                  style: const TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
            Text(message['body'] as String? ?? '', style: TextStyle(color: mine ? Brand.white : Brand.ink, height: 1.5)),
            const SizedBox(height: 2),
            Text(hhmm(message['created_at'] as String?),
                style: TextStyle(color: mine ? Brand.line : Brand.inkMuted, fontSize: 11)),
          ]),
        ),
      ),
    );
  }
}
