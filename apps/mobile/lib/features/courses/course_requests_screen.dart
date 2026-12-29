import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/course_request.dart';
import '../../core/errors.dart';
import '../../core/open_circle.dart' show deliveryModes, weekdaysOrdered;
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../data/api.dart' show TeacherApi;
import '../../data/outbox_op.dart' show ymd;
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// مراكز معلم الدورات وبرامجها المسموحة (spec/125)؛ فارغة لغير معلم الدورات، فتُخفى روابط الطلب.
final courseRequestCentersProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  try {
    return await ref.watch(apiProvider).courseRequestOptions();
  } catch (_) {
    return const []; // بلا اتصال: لا رابط
  }
});

final courseRequestsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).myCourseRequests());
final courseRequestProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => ref.watch(apiProvider).courseRequest(id));

StatusColor _tone(Object? status) => switch (status) {
      'approved' => StatusColors.ok,
      'rejected' => StatusColors.bad,
      'returned' => StatusColors.warn,
      _ => StatusColors.info,
    };

class _Status extends StatelessWidget {
  const _Status(this.status);
  final Object? status;

  @override
  Widget build(BuildContext context) {
    final t = _tone(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(99), border: Border.all(color: t.bd)),
      child: Text(courseRequestStatus[status] ?? '$status', style: TextStyle(color: t.fg, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

/// آخر سبب كُتب مع قرار الإعادة أو الرفض
String? _lastReason(Map<String, dynamic> r) {
  final actions = (((r['workflow'] as Map?)?['actions'] as List?) ?? const []).cast<Map>();
  return actions.where((a) => (a['comment'] as String?)?.trim().isNotEmpty == true).lastOrNull?['comment'] as String?;
}

/// «طلبات الدورات» (D296): طلباتي بحالاتها، وإضافة طلب جديد.
class CourseRequestsScreen extends ConsumerWidget {
  const CourseRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(courseRequestsProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'طلبات فتح الدورات', onBack: () => context.pop()),
        Expanded(
          child: RefreshIndicator(
            color: Brand.gold,
            onRefresh: () => ref.refresh(courseRequestsProvider.future),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              PrimaryButton(label: 'طلب فتح دورة جديدة', icon: Icons.add, onPressed: () => context.push('/course-requests/new')),
              const SizedBox(height: 14),
              ...list.when(
                loading: () => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
                error: (e, _) => [AsyncBody.error(e, onRetry: () => ref.invalidate(courseRequestsProvider))],
                data: (rows) => rows.isEmpty
                    ? const <Widget>[AsyncBody.empty('لا طلبات بعد. أرسل طلب دورتك ليعتمده مشرف المركز ثم مدير الدورات.')]
                    : [
                        for (final r in rows)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: CardBox(
                              stripe: kindStripe('course'),
                              onTap: () => context.push('/course-requests/${r['id']}'),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text(r['name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 16))),
                                  _Status(r['status']),
                                ]),
                                const SizedBox(height: 4),
                                Text('${r['center']} · من ${r['start_date']} إلى ${r['end_date']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
                                if (r['status'] == 'pending' && (r['workflow'] as Map?)?['step_name'] != null)
                                  Text('الطلب الآن عند: ${(r['workflow'] as Map)['step_name']}', style: const TextStyle(color: Brand.navy, fontSize: 13)),
                                if (r['status'] == 'approved' && r['circle_id'] != null) ...[
                                  const SizedBox(height: 10),
                                  OutlineBtn(label: 'إضافة طلاب الدورة', icon: Icons.group_add_outlined, onPressed: () => context.push('/student/new?circle=${r['circle_id']}')),
                                ],
                                if ((r['status'] == 'returned' || r['status'] == 'rejected') && _lastReason(r) != null)
                                  Text('السبب: ${_lastReason(r)}', style: TextStyle(color: _tone(r['status']).fg, fontSize: 13, fontWeight: FontWeight.w700)),
                              ]),
                            ),
                          ),
                      ],
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// طلب واحد: بياناته، وأين وصل، وسجل القرارات، والتعديل إن أُعيد، والإلغاء.
class CourseRequestScreen extends ConsumerStatefulWidget {
  const CourseRequestScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<CourseRequestScreen> createState() => _CourseRequestScreenState();
}

class _CourseRequestScreenState extends ConsumerState<CourseRequestScreen> {
  bool _busy = false;

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إلغاء الطلب'),
        content: const Text('يتوقف اعتماد هذا الطلب، ويمكنك إرسال طلب جديد لاحقاً.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('إلغاء الطلب')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).cancelCourseRequest(widget.id);
      ref.invalidate(courseRequestsProvider);
      ref.invalidate(courseRequestProvider(widget.id));
      if (mounted) showToast(context, 'أُلغي الطلب');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(String circleId) async {
    setState(() => _busy = true);
    // الدورة الجديدة تصل الجهاز مع أول مزامنة بعد الاعتماد
    await ref.read(syncProvider.notifier).syncNow(force: true);
    if (!mounted) return;
    setState(() => _busy = false);
    context.push('/circle/$circleId');
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(courseRequestProvider(widget.id));
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'طلب دورة', onBack: () => context.pop()),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(courseRequestProvider(widget.id))),
            data: (r) => RefreshIndicator(
              color: Brand.gold,
              onRefresh: () => ref.refresh(courseRequestProvider(widget.id).future),
              child: _body(r),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _body(Map<String, dynamic> r) {
    final mine = r['teacher_id'] == ref.watch(currentUidProvider);
    final status = r['status'];
    final workflow = r['workflow'] as Map?;
    final actions = ((workflow?['actions'] as List?) ?? const []).cast<Map>();
    final rows = <(String, String)>[
      ('المركز', '${r['center']}'),
      ('الدورة', '${r['program']}'),
      ('عدد الطلاب', '${r['expected_students']}'),
      ('البداية', '${r['start_date']}'),
      ('النهاية', '${r['end_date']}'),
      ('الأيام', weekdayNames(((r['weekdays'] as List?) ?? const []).cast<num>())),
      ('الوقت', timeRange(r['start_time'] as String, r['end_time'] as String)),
      ('الجنس', circleGenders[r['gender']] ?? '—'),
      ('الانعقاد', deliveryModes[r['delivery_mode']] ?? '—'),
      if (r['location'] != null) ('المكان', '${r['location']}'),
      if (r['meeting_link'] != null) ('الرابط', '${r['meeting_link']}'),
    ];
    // تاريخ الاعتماد بارزاً (D300): آخر موافقة في السلسلة
    final approvedAt = status == 'approved' ? parseDate(actions.where((a) => a['action'] == 'approve').lastOrNull?['at'])?.toLocal() : null;
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (approvedAt != null) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Brand.goldSoft, borderRadius: BorderRadius.circular(16), border: Border.all(color: Brand.gold, width: 2)),
          child: Row(children: [
            const Icon(Icons.event_available, color: Brand.goldText),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('تاريخ الاعتماد :', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
                Text(_when(approvedAt), style: const TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
      ],
      CardBox(
        stripe: kindStripe('course'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(r['name'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge)),
            _Status(status),
          ]),
          const SizedBox(height: 10),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 100, child: Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700))),
                Expanded(child: Text(value, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
              ]),
            ),
          if (status == 'pending' && workflow?['step_name'] != null) Text('الطلب الآن عند: ${workflow!['step_name']}', style: const TextStyle(color: Brand.inkMuted)),
        ]),
      ),
      if (actions.isNotEmpty) ...[
        const SizedBox(height: 14),
        _DecisionLog(actions),
      ],
      const SizedBox(height: 14),
      if (status == 'approved' && r['circle_id'] != null)
        ...[
          // D297: الخطوة التالية من الطلب نفسه
          if (mine) ...[
            PrimaryButton(label: 'إضافة طلاب الدورة', icon: Icons.group_add_outlined, onPressed: () => context.push('/student/new?circle=${r['circle_id']}')),
            const SizedBox(height: 10),
          ],
          OutlineBtn(label: 'صفحة الدورة', icon: Icons.co_present_outlined, onPressed: _busy ? null : () => _open(r['circle_id'] as String)),
        ],
      if (mine && status == 'returned') PrimaryButton(label: 'تعديل وإعادة الإرسال', icon: Icons.edit_outlined, onPressed: () => context.push('/course-requests/${r['id']}/edit')),
      if (mine && (status == 'pending' || status == 'returned')) ...[
        const SizedBox(height: 10),
        OutlineBtn(label: 'إلغاء الطلب', icon: Icons.close, onPressed: _busy ? null : _cancel),
      ],
    ]);
  }
}

String _when(DateTime d) => '${arabicDay(d)} ${d.year}، الساعة ${hhmm(d.toIso8601String())}';

/// «سجل القرارات» (D300): كل قرار في سطر مستقل، بلونه ومن اتخذه وتاريخه.
class _DecisionLog extends StatelessWidget {
  const _DecisionLog(this.actions);
  final List<Map> actions;

  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Brand.navy)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: Brand.gold,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: const Text('سجل القرارات', style: TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          for (final (i, a) in actions.indexed) _row(a, i.isOdd),
        ]),
      );

  Widget _row(Map a, bool shaded) {
    final tone = _tone(switch (a['action']) { 'approve' => 'approved', 'reject' => 'rejected', _ => 'returned' });
    final at = parseDate(a['at'])?.toLocal();
    return Container(
      color: shaded ? Brand.navyLight : Brand.white,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(99), border: Border.all(color: tone.bd)),
            child: Text('${courseRequestActions[a['action']] ?? a['action']}', style: TextStyle(color: tone.fg, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text('${a['actor']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800))),
        ]),
        if (at != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(_when(at), style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700))),
        if (a['comment'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('الملاحظة: ${a['comment']}')),
      ]),
    );
  }
}

/// نموذج الطلب: جديد، أو تعديل المُعاد ([id]).
class CourseRequestFormScreen extends ConsumerWidget {
  const CourseRequestFormScreen({super.key, this.id});
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final centers = ref.watch(_formCentersProvider);
    final current = id == null ? const AsyncData<Map<String, dynamic>?>(null) : ref.watch(courseRequestProvider(id!)).whenData<Map<String, dynamic>?>((r) => r);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: id == null ? 'طلب فتح دورة' : 'تعديل طلب الدورة', onBack: () => Navigator.maybePop(context)),
        Expanded(
          child: centers.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(_formCentersProvider)),
            data: (all) {
              if (all.isEmpty) return const AsyncBody.empty('طلب الدورات لمعلمي الدورات. راجع مشرف مركزك.');
              final block = courseRequestBlock(all);
              if (block != null) return AsyncBody.empty(block);
              return current.when(
                loading: () => const AsyncBody.loading(),
                error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(courseRequestProvider(id!))),
                data: (r) => CourseRequestForm(
                  centers: usableCenters(all),
                  current: r,
                  submit: (args) => ref.read(apiProvider).submitCourseRequest(args),
                  onSent: (sent) {
                    ref.invalidate(courseRequestsProvider);
                    if (id != null) ref.invalidate(courseRequestProvider(id!));
                    showToast(context, 'أُرسل الطلب إلى مشرف المركز');
                    if (id != null) {
                      context.pop();
                    } else {
                      context.pushReplacement('/course-requests/${sent['id']}');
                    }
                  },
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// كـ [courseRequestCentersProvider] لكنه يُظهر خطأ الاتصال في النموذج
final _formCentersProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).courseRequestOptions());

class CourseRequestForm extends StatefulWidget {
  const CourseRequestForm({super.key, required this.centers, required this.submit, required this.onSent, this.current});
  final List<Map<String, dynamic>> centers;
  final Map<String, dynamic>? current;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> args) submit;
  final ValueChanged<Map<String, dynamic>> onSent;

  @override
  State<CourseRequestForm> createState() => _CourseRequestFormState();
}

class _CourseRequestFormState extends State<CourseRequestForm> {
  final _opId = TeacherApi.newOpId();
  Map<String, dynamic>? get _r => widget.current;
  late String? _center = _r?['center_id'] as String? ?? (widget.centers.length == 1 ? widget.centers.first['id'] as String : null);
  late String? _program = _programs.any((p) => p['id'] == _r?['program_id']) ? _r!['program_id'] as String : null;
  late final _name = TextEditingController(text: _r?['name'] as String? ?? '');
  late final _students = TextEditingController(text: _r?['expected_students']?.toString() ?? '');
  late final _location = TextEditingController(text: _r?['location'] as String? ?? '');
  late final _link = TextEditingController(text: _r?['meeting_link'] as String? ?? '');
  late String? _start = _r?['start_date'] as String?;
  late String? _end = _r?['end_date'] as String?;
  late String? _from = _r?['start_time'] == null ? null : hm(_r!['start_time'] as String);
  late String? _to = _r?['end_time'] == null ? null : hm(_r!['end_time'] as String);
  late final Set<int> _days = {...((_r?['weekdays'] as List?) ?? const []).cast<num>().map((d) => d.toInt())};
  late String _gender = _r?['gender'] as String? ?? 'mixed';
  late String _delivery = _r?['delivery_mode'] as String? ?? 'in_person';
  bool _busy = false;
  String? _error;

  List<Map<String, dynamic>> get _programs =>
      ((widget.centers.where((c) => c['id'] == _center).firstOrNull?['programs'] as List?) ?? const []).cast<Map<String, dynamic>>();

  @override
  void dispose() {
    for (final c in [_name, _students, _location, _link]) {
      c.dispose();
    }
    super.dispose();
  }

  void _pickProgram(String? id) => setState(() {
        _program = id;
        final g = _programs.where((p) => p['id'] == id).firstOrNull;
        if (g == null) return;
        // خصائص البرنامج تُقترح وتبقى قابلة للتعديل
        if (_name.text.trim().isEmpty) _name.text = g['name'] as String? ?? '';
        if (circleGenders.containsKey(g['gender'])) _gender = g['gender'] as String;
        if (_students.text.isEmpty && g['capacity'] != null) _students.text = '${g['capacity']}';
        if (deliveryModes.containsKey(g['delivery_mode'])) _delivery = g['delivery_mode'] as String;
      });

  Future<void> _date(String? current, ValueChanged<String> set) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: parseDate(current) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (d != null && mounted) setState(() => set(ymd(d)));
  }

  Future<void> _time(String? current, ValueChanged<String> set) async {
    final p = current?.split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: p == null ? const TimeOfDay(hour: 16, minute: 0) : TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    if (t != null && mounted) setState(() => set('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}'));
  }

  Future<void> _submit() async {
    final r = courseRequestArgs(
      center: _center,
      program: _program,
      name: _name.text,
      students: _students.text,
      startDate: _start,
      endDate: _end,
      weekdays: _days,
      startTime: _from,
      endTime: _to,
      gender: _gender,
      deliveryMode: _delivery,
      location: _location.text,
      meetingLink: _delivery == 'in_person' ? '' : _link.text,
      opId: _opId,
      requestId: _r?['id'] as String?,
    );
    if (r.args == null) return setState(() => _error = 'أكمل أو صحّح: ${r.fields.join('، ')}');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sent = await widget.submit(r.args!);
      if (mounted) widget.onSent(sent);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _f(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
        ]),
      );

  Widget _drop(String key, String? value, Map<String, String> items, ValueChanged<String?>? onChanged, String hint) => DropdownButtonFormField<String>(
        key: ValueKey('$key-$value-${items.length}'),
        initialValue: value,
        isExpanded: true,
        hint: Text(hint),
        items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
        onChanged: onChanged,
      );

  Widget _pick(String key, String? value, IconData icon, VoidCallback onTap) =>
      OutlineBtn(key: ValueKey(key), label: value ?? 'اختر', icon: icon, onPressed: onTap);

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(17, 14, 17, 28), children: [
        _f('المركز', _drop('center', _center, {for (final c in widget.centers) c['id'] as String: c['name'] as String}, _r != null || widget.centers.length == 1 ? null : (v) => setState(() {
              _center = v;
              _program = null;
            }), 'اختر المركز')),
        _f('الدورة', _drop('program', _program, {for (final p in _programs) p['id'] as String: p['name'] as String}, _center == null ? null : _pickProgram, 'اختر الدورة')),
        _f('اسم الدورة في المركز', TextField(controller: _name, maxLength: 120, decoration: const InputDecoration(counterText: ''))),
        _f('عدد الطلاب', TextField(controller: _students, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly])),
        Row(children: [
          Expanded(child: _f('تاريخ البداية', _pick('start', _start, Icons.event, () => _date(_start, (v) => _start = v)))),
          const SizedBox(width: 10),
          Expanded(child: _f('تاريخ النهاية', _pick('end', _end, Icons.event, () => _date(_end ?? _start, (v) => _end = v)))),
        ]),
        _f(
          'أيام الدورة',
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (iso, label) in weekdaysOrdered)
              FilterChip(
                label: Text(label),
                selected: _days.contains(iso),
                onSelected: (v) => setState(() => v ? _days.add(iso) : _days.remove(iso)),
                selectedColor: Brand.navy,
                labelStyle: TextStyle(color: _days.contains(iso) ? Brand.white : Brand.navy, fontWeight: FontWeight.w700),
                checkmarkColor: Brand.white,
                side: BorderSide(color: _days.contains(iso) ? Brand.navy : Brand.line),
                backgroundColor: Brand.white,
              ),
          ]),
        ),
        Row(children: [
          Expanded(child: _f('من الساعة', _pick('from', _from, Icons.schedule, () => _time(_from, (v) => _from = v)))),
          const SizedBox(width: 10),
          Expanded(child: _f('إلى الساعة', _pick('to', _to, Icons.schedule, () => _time(_to ?? _from, (v) => _to = v)))),
        ]),
        _f('الجنس', _drop('gender', _gender, circleGenders, (v) => setState(() => _gender = v ?? 'mixed'), '')),
        _f('طريقة الانعقاد', _drop('delivery', _delivery, deliveryModes, (v) => setState(() => _delivery = v ?? 'in_person'), '')),
        _f('المكان', TextField(controller: _location, maxLength: 200, decoration: const InputDecoration(counterText: ''))),
        if (_delivery != 'in_person')
          _f('رابط اللقاء', TextField(controller: _link, maxLength: 500, textDirection: TextDirection.ltr, keyboardType: TextInputType.url, decoration: const InputDecoration(counterText: '', hintText: 'https://'))),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
        PrimaryButton(label: 'إرسال للاعتماد', icon: Icons.send, busy: _busy, onPressed: _submit),
      ]);
}
