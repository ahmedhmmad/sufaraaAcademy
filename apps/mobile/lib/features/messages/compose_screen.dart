import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// «رسالة جديدة» (ComposeForm في الويب؛ D158 م-ج): بحث عن المستلمين المسموحين (يحددهم الخادم بحسب دورك) ثم الموضوع والنص.
class ComposeScreen extends ConsumerStatefulWidget {
  const ComposeScreen({super.key});

  @override
  ConsumerState<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends ConsumerState<ComposeScreen> {
  final _q = TextEditingController();
  final _subject = TextEditingController();
  final _body = TextEditingController();
  List<Map<String, dynamic>> _results = const [];
  final List<Map<String, dynamic>> _chosen = [];
  Timer? _debounce;
  int _seq = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_q, _subject, _body]) {
      c.dispose();
    }
    super.dispose();
  }

  void _search(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final mine = ++_seq;
      try {
        final r = (await ref.read(apiProvider).messageRecipients(q)).cast<Map<String, dynamic>>();
        if (mounted && mine == _seq) setState(() => _results = r);
      } catch (e) {
        if (mounted) setState(() => _error = ApiError.from(e).message);
      }
    });
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final c = await ref.read(apiProvider).startConversation(
            [for (final r in _chosen) r['id'] as String],
            _subject.text.trim().isEmpty ? null : _subject.text.trim(),
            _body.text.trim(),
          );
      if (mounted) context.pushReplacement('/conversation/${c['id']}');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _chosen.isNotEmpty && _body.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: const Text('رسالة جديدة', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: [
        const Text('إلى :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (_chosen.isNotEmpty)
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in _chosen)
              InputChip(
                label: Text('${c['name']}'),
                onDeleted: () => setState(() => _chosen.remove(c)),
                backgroundColor: Brand.goldSoft,
                side: const BorderSide(color: Brand.gold),
              ),
          ]),
        const SizedBox(height: 6),
        TextField(
          controller: _q,
          onChanged: _search,
          decoration: const InputDecoration(hintText: 'ابحث باسم المستلم…', prefixIcon: Icon(Icons.search)),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 4, bottom: 6),
          child: Text('يظهر هنا من يحق لك مراسلته فقط', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
        ),
        Container(
          constraints: const BoxConstraints(maxHeight: 230),
          decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
          child: _results.isEmpty
              ? const Padding(padding: EdgeInsets.all(18), child: Center(child: Text('لا نتائج.', style: TextStyle(color: Brand.inkMuted))))
              : ListView(shrinkWrap: true, children: [
                  for (final r in _results)
                    ListTile(
                      dense: true,
                      enabled: !_chosen.any((c) => c['id'] == r['id']),
                      title: Text('${r['name']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                      subtitle: Text('${r['hint'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => setState(() => _chosen.add(r)),
                    ),
                ]),
        ),
        const SizedBox(height: 14),
        const Text('الموضوع (اختياري) :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(controller: _subject, maxLength: 200),
        const Text('الرسالة :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(controller: _body, maxLines: 6, maxLength: 5000, onChanged: (_) => setState(() {})),
        if (_error != null) Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        PrimaryButton(
          label: _chosen.isEmpty ? 'إرسال' : 'إرسال إلى ${_chosen.length}',
          icon: Icons.send_outlined,
          busy: _busy,
          onPressed: ready ? _send : null,
        ),
      ]),
    );
  }
}
