import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../shell/top_bar.dart';

/// «الأرشيف»: التعاميم والكتب (D124، D155؛ في التطبيق D158 م-ج ت-5): الوارد إليك، والصادر منك، والمسودات وما ينتظر توقيعك.
/// من يكتب بالتسلسل (D155) يكتب كتاباً إلى من يحق له مخاطبته فقط، والخادم يفرض ذلك.
final lettersCountsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(apiProvider).lettersCounts());

final lettersPageProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, tab) => ref.watch(apiProvider).lettersPage(tab));

const letterStatus = {'draft': 'مسودة', 'issuing': 'قيد الإصدار', 'issued': 'صادر', 'cancelled': 'ملغى'};
const letterKind = {'circular': 'تعميم', 'letter': 'كتاب', 'minutes': 'محضر'};

class ArchiveScreen extends ConsumerStatefulWidget {
  const ArchiveScreen({super.key, this.embedded = false});

  /// داخل الشريط السفلي (شريط التطبيق العلوي) أو مدفوعة من «المزيد» (شريط بسهم رجوع)
  final bool embedded;

  @override
  ConsumerState<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends ConsumerState<ArchiveScreen> {
  String _tab = 'inbox';

  void _refresh() {
    ref.invalidate(lettersCountsProvider);
    ref.invalidate(lettersPageProvider);
  }

  @override
  Widget build(BuildContext context) {
    final counts = ref.watch(lettersCountsProvider).value;
    final page = ref.watch(lettersPageProvider(_tab));
    final unread = (counts?['inbox_unread'] as num?)?.toInt() ?? 0;
    final toSign = (counts?['to_sign'] as num?)?.toInt() ?? 0;
    return Scaffold(
      appBar: widget.embedded
          ? const TopBar(subtitle: 'الأرشيف')
          : AppBar(
              backgroundColor: Brand.paper,
              surfaceTintColor: Brand.paper,
              title: const Text('الأرشيف', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
            ),
      floatingActionButton: counts?['can_write'] == true
          ? FloatingActionButton.extended(
              onPressed: () async {
                await context.push('/letters/new');
                _refresh();
              },
              backgroundColor: Brand.gold,
              foregroundColor: Brand.navy,
              icon: const Icon(Icons.edit_note),
              label: const Text('كتاب جديد', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: RefreshIndicator(
        color: Brand.gold,
        onRefresh: () async => _refresh(),
        child: ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 96), children: [
          const PageTitle(kicker: 'التعاميم والكتب', title: 'الأرشيف', description: 'ما ورد إليك وما صدر منك ومسوداتك'),
          if (counts?['hierarchy_only'] == true)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('تكتب بالتسلسل الإداري: إلى من يحق لك مخاطبته فقط.', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
            ),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              for (final (t, label) in [('inbox', 'الوارد${unread > 0 ? ' ($unread)' : ''}'), ('outbox', 'الصادر'), ('drafts', 'المسودات${toSign > 0 ? ' ($toSign)' : ''}')])
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _tab = t),
                    borderRadius: BorderRadius.circular(11),
                    child: Container(
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _tab == t ? Brand.white : null, borderRadius: BorderRadius.circular(11)),
                      child: Text(label, style: TextStyle(color: _tab == t ? Brand.navy : Brand.inkMuted, fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 14),
          ...page.when(
            loading: () => [const SizedBox(height: 200, child: AsyncBody.loading())],
            error: (e, _) => [SizedBox(height: 260, child: AsyncBody.error(e, onRetry: _refresh))],
            data: (p) {
              final items = (p['items'] as List? ?? const []).cast<Map<String, dynamic>>();
              if (items.isEmpty) {
                return [
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: AsyncBody.empty(switch (_tab) {
                      'inbox' => 'لا شيء وارد إليك بعد.',
                      'outbox' => 'لا شيء صادر بعد.',
                      _ => 'لا مسودات ولا شيء ينتظر توقيعك.',
                    }),
                  ),
                ];
              }
              return [
                for (final l in items)
                  LetterCard(l: l, onTap: () async {
                    await context.push('/letters/${l['id']}');
                    _refresh();
                  }),
              ];
            },
          ),
        ]),
      ),
    );
  }
}

class LetterCard extends StatelessWidget {
  const LetterCard({super.key, required this.l, required this.onTap});
  final Map<String, dynamic> l;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = l['status'] == 'issued' && l['to_me'] == true && l['my_read_at'] == null;
    final pendingSign = l['my_signature_pending'] == true && l['status'] == 'draft';
    final date = parseDate(l['issued_on'] ?? l['created_at']);
    final status = l['status'] as String? ?? 'draft';
    final tone = switch (status) { 'issued' => StatusColors.ok, 'cancelled' => StatusColors.bad, _ => null };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        onTap: onTap,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconTile(l['kind'] == 'circular' ? Icons.campaign_outlined : Icons.description_outlined, gold: unread || pendingSign),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l['title'] as String? ?? '', style: TextStyle(color: Brand.navy, fontWeight: unread ? FontWeight.w800 : FontWeight.w700)),
              if ((l['subject'] as String?)?.isNotEmpty == true)
                Text(l['subject'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.ink, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _Pill(letterStatus[status] ?? status, tone),
                Text(letterKind[l['kind']] ?? '', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
                if (unread) const _Pill('جديد', null, gold: true),
                if (pendingSign) const _Pill('بانتظار توقيعك', null, gold: true),
                if (date != null) Text('${date.day}/${date.month}/${date.year}', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
                if (l['creator'] != null) Text('${l['creator']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
              ]),
            ]),
          ),
          if (l['ref_number'] != null && status != 'issuing')
            Text('${l['ref_number']}', textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.tone, {this.gold = false});
  final String text;
  final StatusColor? tone;
  final bool gold;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: gold ? Brand.goldSoft : tone?.bg ?? Brand.navyLight,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: TextStyle(color: gold ? Brand.goldText : tone?.fg ?? Brand.navy, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}
