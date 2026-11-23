import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../shell/top_bar.dart';

/// «الطلبات» (الطلبيات/الاحتياجات D86؛ في التطبيق D158 م-د): طلباتي بحالاتها، وطلبية جديدة لمركزي، وتفاصيلها وسجلها،
/// وتعديل المسودة أو المُعادة وإعادة تقديمها، وإلغاؤها. الاعتماد والتنفيذ للإدارة على الويب. القواعد كلها في الخادم.
const requestStatus = {
  'draft': ('مسودة', null),
  'in_review': ('قيد الاعتماد', 'info'),
  'returned': ('أُعيدت للتعديل', 'warn'),
  'approved': ('معتمدة', 'ok'),
  'rejected': ('مرفوضة', 'bad'),
  'in_execution': ('قيد التنفيذ', 'warn'),
  'done': ('تم التنفيذ', 'ok'),
  'closed': ('مغلقة', null),
  'cancelled': ('ملغاة', null),
};
const _actions = {
  'created': 'أُنشئت الطلبية',
  'submitted': 'أُرسلت للاعتماد',
  'edited': 'عُدِّلت',
  'step_approved': 'اعتُمدت خطوة',
  'returned': 'أُعيدت لصاحب الطلب للتعديل',
  'returned_to_step': 'أُعيدت للخطوة السابقة بالتعديلات',
  'resubmitted': 'أُعيد تقديمها بعد التعديل',
  'approved': 'اعتُمدت نهائياً',
  'rejected': 'رُفضت',
  'execution_started': 'بدأ التنفيذ',
  'fulfilled': 'تم التنفيذ',
  'cancelled': 'أُلغيت',
};

StatusColor? _tone(String? t) => switch (t) { 'ok' => StatusColors.ok, 'bad' => StatusColors.bad, 'warn' => StatusColors.warn, 'info' => StatusColors.info, _ => null };

final myRequestsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).myRequests());
final requestDetailProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => ref.watch(apiProvider).requestDetail(id));

class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(myRequestsProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: const Text('الطلبات', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/requests/new');
          ref.invalidate(myRequestsProvider);
        },
        backgroundColor: Brand.gold,
        foregroundColor: Brand.navy,
        icon: const Icon(Icons.add),
        label: const Text('طلبية جديدة', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(myRequestsProvider)),
        data: (list) => RefreshIndicator(
          color: Brand.gold,
          onRefresh: () => ref.refresh(myRequestsProvider.future),
          child: ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 96), children: [
            const PageTitle(kicker: 'الطلبات الإدارية', title: 'طلباتي', description: 'احتياجات حلقتك ومركزك وحالة اعتمادها'),
            if (list.isEmpty) const Padding(padding: EdgeInsets.only(top: 40), child: AsyncBody.empty('لا طلبات بعد')),
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SoftCard(
                  onTap: () async {
                    await context.push('/requests/${r['id']}');
                    ref.invalidate(myRequestsProvider);
                  },
                  child: Row(children: [
                    const IconTile(Icons.inventory_2_outlined, gold: true),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${r['title']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          StatusPill(r['status'] as String?),
                          if (r['priority'] == 'urgent') Text('عاجلة', style: TextStyle(color: StatusColors.bad.fg, fontSize: 12, fontWeight: FontWeight.w700)),
                          if (r['number'] != null) Text('${r['number']}', textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
                        ]),
                      ]),
                    ),
                    const Icon(Icons.chevron_left, color: Brand.inkMuted),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});
  final String? status;

  @override
  Widget build(BuildContext context) {
    final s = requestStatus[status];
    final t = _tone(s?.$2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: t?.bg ?? Brand.navyLight, borderRadius: BorderRadius.circular(20)),
      child: Text(s?.$1 ?? '$status', style: TextStyle(color: t?.fg ?? Brand.navy, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

class RequestDetailScreen extends ConsumerStatefulWidget {
  const RequestDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<RequestDetailScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(requestDetailProvider(widget.id));
    final uid = ref.watch(currentUidProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: const Text('الطلبية', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(requestDetailProvider(widget.id))),
        data: (d) {
          final r = d['request'] as Map<String, dynamic>;
          final items = (d['items'] as List).cast<Map<String, dynamic>>();
          final events = (d['events'] as List).cast<Map<String, dynamic>>();
          final status = r['status'] as String?;
          final editable = (status == 'draft' || status == 'returned') && r['requester_id'] == uid;
          final reviewed = ['approved', 'in_execution', 'done', 'closed', 'rejected'].contains(status) || items.any((i) => i['approved_quantity'] != null);
          return ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: [
            Text('${r['title']}', style: const TextStyle(color: Brand.navy, fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              StatusPill(status),
              if (r['number'] != null) Text('${r['number']}', textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.inkMuted)),
              if (r['priority'] == 'urgent') Text('عاجلة', style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
            ]),
            if ((r['decision_note'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: 10),
              CardBox(color: Brand.goldSoft, child: Text('ملاحظة الإدارة: ${r['decision_note']}', style: const TextStyle(color: Brand.navy))),
            ],
            if ((r['justification'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: 10),
              Text.rich(TextSpan(children: [
                const TextSpan(text: 'المبرر : ', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
                TextSpan(text: '${r['justification']}', style: const TextStyle(color: Brand.navy)),
              ])),
            ],
            if (r['needed_by'] != null)
              Text.rich(TextSpan(children: [
                const TextSpan(text: 'مطلوبة قبل : ', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
                TextSpan(text: '${r['needed_by']}'.replaceAll('-', '/'), style: const TextStyle(color: Brand.navy)),
              ])),
            const SizedBox(height: 14),
            const Text('البنود', style: TextStyle(color: Brand.navy, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final i in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CardBox(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${i['name']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                    Text(
                      '${i['quantity']} ${i['unit'] ?? ''}${i['unit_price'] != null ? ' × ${i['unit_price']}' : ''}',
                      style: const TextStyle(color: Brand.ink),
                    ),
                    if (reviewed)
                      Text(
                        i['approved_quantity'] == 0
                            ? 'المعتمد: محذوف'
                            : 'المعتمد: ${i['approved_quantity'] ?? i['quantity']} ${i['unit'] ?? ''}${(i['approved_unit_price'] ?? i['unit_price']) != null ? ' × ${i['approved_unit_price'] ?? i['unit_price']}' : ''}',
                        style: TextStyle(color: i['approved_quantity'] == 0 ? StatusColors.bad.fg : StatusColors.ok.fg, fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    if ([i['note'], if (i['approved_note'] != null) 'الإدارة: ${i['approved_note']}'].where((x) => x != null && '$x'.isNotEmpty).isNotEmpty)
                      Text(
                        [i['note'], if (i['approved_note'] != null) 'الإدارة: ${i['approved_note']}'].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                        style: const TextStyle(color: Brand.inkMuted, fontSize: 12),
                      ),
                  ]),
                ),
              ),
            if (events.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('السجل', style: TextStyle(color: Brand.navy, fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final e in events)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(padding: EdgeInsets.only(top: 6), child: Icon(Icons.circle, size: 8, color: Brand.gold)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_actions[e['action']] ?? e['action']}${(e['note'] as String?)?.isNotEmpty == true ? ': ${e['note']}' : ''} · ${(e['created_at'] as String).substring(0, 10).replaceAll('-', '/')}',
                        style: const TextStyle(color: Brand.ink, fontSize: 13),
                      ),
                    ),
                  ]),
                ),
            ],
            if (editable) ...[
              const SizedBox(height: 14),
              PrimaryButton(
                label: status == 'returned' ? 'تعديل وإعادة التقديم' : 'تعديل المسودة',
                icon: Icons.edit_outlined,
                onPressed: () async {
                  await context.push('/requests/${widget.id}/edit');
                  ref.invalidate(requestDetailProvider(widget.id));
                },
              ),
              const SizedBox(height: 8),
              OutlineBtn(
                label: 'إلغاء الطلبية',
                icon: Icons.close,
                onPressed: _busy
                    ? null
                    : () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Text('إلغاء الطلبية'),
                            content: const Text('إلغاء الطلبية نهائياً؟'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
                              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('إلغاء الطلبية')),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        setState(() => _busy = true);
                        try {
                          await ref.read(apiProvider).cancelRequest(widget.id);
                          ref.invalidate(requestDetailProvider(widget.id));
                          if (context.mounted) showToast(context, 'أُلغيت الطلبية');
                        } catch (e) {
                          if (context.mounted) showToast(context, ApiError.from(e).message, error: true);
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
              ),
            ],
          ]);
        },
      ),
    );
  }
}

/// طلبية جديدة أو تعديل المسودة أو المُعادة (RequestForm في الويب): المركز والنوع والقسم والعنوان والموعد والأولوية والمبرر والبنود
class RequestFormScreen extends ConsumerStatefulWidget {
  const RequestFormScreen({super.key, this.id});
  final String? id;

  @override
  ConsumerState<RequestFormScreen> createState() => _RequestFormScreenState();
}

class _Item {
  _Item({String name = '', String quantity = '1', String unit = '', String price = '', String note = ''})
      : name = TextEditingController(text: name),
        quantity = TextEditingController(text: quantity),
        unit = TextEditingController(text: unit),
        price = TextEditingController(text: price),
        note = TextEditingController(text: note);
  final TextEditingController name, quantity, unit, price, note;
  void dispose() {
    for (final c in [name, quantity, unit, price, note]) {
      c.dispose();
    }
  }
}

class _RequestFormScreenState extends ConsumerState<RequestFormScreen> {
  final _title = TextEditingController();
  final _why = TextEditingController();
  final _items = <_Item>[_Item()];
  String? _center;
  String? _type;
  String? _department;
  String _priority = 'normal';
  String? _neededBy;
  String? _status;
  String? _initialDepartment;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _centers = const [];
  List<Map<String, dynamic>> _types = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _why.dispose();
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final api = ref.read(apiProvider);
    try {
      final me = await ref.read(meProvider.future);
      final ids = {
        for (final m in (me['memberships'] as List? ?? const []).cast<Map>())
          if (m['role'] == 'teacher' || m['role'] == 'center_supervisor') '${m['center_id']}',
      }.toList();
      final results = await Future.wait([api.centersByIds(ids), api.requestTypes()]);
      _centers = results[0];
      _types = results[1];
      if (_centers.length == 1) _center = _centers.first['id'] as String;
      if (widget.id != null) {
        final d = await api.requestDetail(widget.id!);
        final r = d['request'] as Map<String, dynamic>;
        _status = r['status'] as String?;
        _title.text = r['title'] as String? ?? '';
        _why.text = r['justification'] as String? ?? '';
        _neededBy = r['needed_by'] as String?;
        _type = r['type_id'] as String?;
        _department = r['department'] as String?;
        _initialDepartment = _department;
        _center = r['center_id'] as String?;
        for (final i in _items) {
          i.dispose();
        }
        _items
          ..clear()
          ..addAll([
            for (final i in (d['items'] as List).cast<Map<String, dynamic>>())
              _Item(
                name: '${i['name']}',
                quantity: '${i['quantity']}',
                unit: i['unit'] as String? ?? '',
                price: i['unit_price'] == null ? '' : '${i['unit_price']}',
                note: i['note'] as String? ?? '',
              ),
          ]);
        if (_items.isEmpty) _items.add(_Item());
      }
    } catch (e) {
      _error = ApiError.from(e).message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save({required bool submit}) async {
    final items = [
      for (final i in _items.where((i) => i.name.text.trim().isNotEmpty))
        {
          'name': i.name.text.trim(),
          'quantity': num.tryParse(i.quantity.text.trim()) ?? 0,
          'unit': i.unit.text.trim().isEmpty ? null : i.unit.text.trim(),
          'unit_price': i.price.text.trim().isEmpty ? null : num.tryParse(i.price.text.trim()),
          'note': i.note.text.trim().isEmpty ? null : i.note.text.trim(),
        },
    ];
    if (_center == null) return setState(() => _error = 'اختر المركز');
    if (_title.text.trim().length < 2) return setState(() => _error = 'اكتب عنوان الطلبية');
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(apiProvider);
    final common = {'p_title': _title.text.trim(), 'p_justification': _why.text.trim(), 'p_needed_by': _neededBy, 'p_items': items};
    try {
      if (widget.id != null) {
        // كالويب: القسم أولاً إن تغيّر، ثم الحفظ (والإرسال إن طُلب)
        if (_department != _initialDepartment) await api.setRequestDepartment(widget.id!, _department);
        await api.saveRequest({'p_id': widget.id, ...common, 'p_submit': submit});
      } else if (_department == null) {
        await api.createRequest({'p_center': _center, 'p_priority': _priority, ...common, 'p_submit': submit, 'p_type': _type});
      } else {
        final c = await api.createRequest({'p_center': _center, 'p_priority': _priority, ...common, 'p_submit': false, 'p_type': _type});
        await api.setRequestDepartment(c['id'] as String, _department);
        if (submit) await api.saveRequest({'p_id': c['id'], ...common, 'p_submit': true});
      }
      if (!mounted) return;
      showToast(context, submit ? 'أُرسلت الطلبية للاعتماد' : 'حُفظت المسودة');
      context.pop();
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _f(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final edit = widget.id != null;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: Text(
          edit ? (_status == 'returned' ? 'تعديل الطلبية وإعادة تقديمها' : 'تعديل المسودة') : 'طلبية جديدة',
          style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: _loading
          ? const AsyncBody.loading()
          : ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: [
              if (!edit && _centers.length > 1)
                _f(
                  'المركز',
                  DropdownButtonFormField<String>(
                    initialValue: _center,
                    isExpanded: true,
                    hint: const Text('اختر المركز'),
                    items: [for (final c in _centers) DropdownMenuItem(value: c['id'] as String, child: Text('${c['name']}'))],
                    onChanged: (v) => setState(() => _center = v),
                  ),
                ),
              if (!edit)
                _f(
                  'نوع الطلبية',
                  DropdownButtonFormField<String?>(
                    initialValue: _type,
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('بلا نوع')),
                      for (final t in _types) DropdownMenuItem<String?>(value: t['id'] as String, child: Text('${t['name']}')),
                    ],
                    onChanged: (v) => setState(() => _type = v),
                  ),
                ),
              _f(
                'القسم',
                DropdownButtonFormField<String?>(
                  initialValue: _department,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem<String?>(value: null, child: Text('عامة (بلا قسم)')),
                    DropdownMenuItem<String?>(value: 'hifz', child: Text('حلقات التحفيظ')),
                    DropdownMenuItem<String?>(value: 'course', child: Text('الدورات')),
                  ],
                  onChanged: (v) => setState(() => _department = v),
                ),
              ),
              _f('عنوان الطلبية', TextField(controller: _title, maxLength: 200)),
              _f(
                'مطلوبة قبل',
                InkWell(
                  onTap: () async {
                    final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)), initialDate: DateTime.now());
                    if (d != null) setState(() => _neededBy = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
                    child: Text(_neededBy ?? 'اختر التاريخ (اختياري)', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: TextStyle(color: _neededBy == null ? Brand.inkMuted : Brand.navy)),
                  ),
                ),
              ),
              if (!edit)
                _f(
                  'الأولوية',
                  SegmentedButton<String>(
                    segments: const [ButtonSegment(value: 'normal', label: Text('عادية')), ButtonSegment(value: 'urgent', label: Text('عاجلة'))],
                    selected: {_priority},
                    onSelectionChanged: (s) => setState(() => _priority = s.first),
                  ),
                ),
              _f('المبرر', TextField(controller: _why, maxLength: 2000, maxLines: 3)),
              const Text('البنود المطلوبة', style: TextStyle(color: Brand.navy, fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (var k = 0; k < _items.length; k++)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
                  child: Column(children: [
                    TextField(controller: _items[k].name, decoration: const InputDecoration(labelText: 'البند (مثل: مصاحف)')),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _items[k].quantity,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: const InputDecoration(labelText: 'الكمية'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: _items[k].unit, decoration: const InputDecoration(labelText: 'الوحدة'))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _items[k].price,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: const InputDecoration(labelText: 'السعر التقديري'),
                        ),
                      ),
                    ]),
                    TextField(controller: _items[k].note, decoration: const InputDecoration(labelText: 'ملاحظة (اختيارية)')),
                    if (_items.length > 1)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(onPressed: () => setState(() => _items.removeAt(k).dispose()), child: const Text('حذف البند')),
                      ),
                  ]),
                ),
              if (_items.length < 40) TextButton.icon(onPressed: () => setState(() => _items.add(_Item())), icon: const Icon(Icons.add), label: const Text('إضافة بند')),
              if (_error != null) Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              PrimaryButton(label: _status == 'returned' ? 'إعادة التقديم' : 'إرسال للاعتماد', icon: Icons.send_outlined, busy: _busy, onPressed: () => _save(submit: true)),
              const SizedBox(height: 8),
              OutlineBtn(label: 'حفظ مسودة', onPressed: _busy ? null : () => _save(submit: false)),
            ]),
    );
  }
}
