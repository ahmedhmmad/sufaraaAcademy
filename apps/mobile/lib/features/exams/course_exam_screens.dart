import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/course_exam.dart';
import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../data/api.dart' show TeacherApi;
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// اختبارات دوراتي بكل حالاتها (my_course_exams، D296)؛ تحتاج اتصالاً، والرصد نفسه يعمل دونه.
final courseExamsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).myCourseExams());

/// دورات المعلم في اللقطة (تشمل الأسبوعية التي لا تظهر في حلقات اليوم)
final myCoursesProvider = Provider<List<Map<String, dynamic>>>((ref) => ref.watch(localViewsProvider).value?.circlesOf('course') ?? const []);

StatusColor courseExamTone(Object? status) => switch (status) {
      'approved' => StatusColors.ok,
      'reopened' => StatusColors.bad,
      'scoring' || 'scored' || 'pending_department' => StatusColors.warn,
      _ => StatusColors.info,
    };

class CourseExamStatusTag extends StatelessWidget {
  const CourseExamStatusTag(this.status, {super.key});
  final Object? status;

  @override
  Widget build(BuildContext context) {
    final t = courseExamTone(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(99), border: Border.all(color: t.bd)),
      child: Text(courseExamStatus[status] ?? '$status', style: TextStyle(color: t.fg, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

/// بطاقة اختبار دورة في «الاختبارات»
class CourseExamCard extends StatelessWidget {
  const CourseExamCard(this.e, {super.key});
  final Map<String, dynamic> e;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: CardBox(
          stripe: kindStripe('course'),
          onTap: () => context.push('/course-exam/${e['id']}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(e['title'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              CourseExamStatusTag(e['status']),
            ]),
            const SizedBox(height: 4),
            Text('${(e['circle'] as Map?)?['name'] ?? ''} · رُصد ${e['scored']} من ${e['candidates']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
          ]),
        ),
      );
}

/// اختبار دورة: لجنته وبنوده، والخطوة التالية بحسب حالته (بدء الرصد، الرصد، التعديل قبل الرصد، الإلغاء).
class CourseExamScreen extends ConsumerStatefulWidget {
  const CourseExamScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<CourseExamScreen> createState() => _CourseExamScreenState();
}

class _CourseExamScreenState extends ConsumerState<CourseExamScreen> {
  bool _busy = false;

  /// ينفّذ [f] ثم يحدّث القائمة واللقطة (فيها ورقة الرصد دون اتصال)
  Future<bool> _run(Future<Object?> Function() f, String done) async {
    setState(() => _busy = true);
    try {
      await f();
      await ref.read(syncProvider.notifier).syncNow(force: true);
      ref.invalidate(courseExamsProvider);
      if (mounted) showToast(context, done);
      return true;
    } catch (e) {
      ref.invalidate(courseExamsProvider); // تغيّر من جهاز آخر: نعرض الحالة الحالية
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startScoring(Map<String, dynamic> e) async {
    final ok = await _run(() => ref.read(apiProvider).setExamStatus(widget.id, 'scoring', _version(e)), 'ابدأ رصد الدرجات');
    if (ok && mounted) context.push('/exam/${widget.id}');
  }

  int _version(Map<String, dynamic> e) => (e['version'] as num).toInt();

  Future<void> _cancel(Map<String, dynamic> e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إلغاء الاختبار'),
        content: Text('يُلغى «${e['title']}»، ويمكنك إنشاء اختبار غيره.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('إلغاء الاختبار')),
        ],
      ),
    );
    if (ok != true) return;
    if (await _run(() => ref.read(apiProvider).setExamStatus(widget.id, 'cancelled', _version(e)), 'أُلغي الاختبار') && mounted) context.pop();
  }

  Future<void> _edit(Map<String, dynamic> e, {required bool items}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _CourseExamEditScreen(exam: e, items: items)));
    ref.invalidate(courseExamsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(courseExamsProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'اختبار دورة', onBack: () => context.pop()),
        Expanded(
          child: list.when(
            skipLoadingOnRefresh: true,
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(courseExamsProvider)),
            data: (rows) {
              final e = rows.where((x) => x['id'] == widget.id).firstOrNull;
              if (e == null) return const AsyncBody.empty('الاختبار ملغى أو لم يعد من اختباراتك');
              return RefreshIndicator(color: Brand.gold, onRefresh: () => ref.refresh(courseExamsProvider.future), child: _body(e));
            },
          ),
        ),
      ]),
    );
  }

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 90, child: Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700))),
          Expanded(child: Text(value, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
        ]),
      );

  Widget _body(Map<String, dynamic> e) {
    final status = e['status'] as String? ?? '';
    final canScore = e['can_score'] == true;
    final canEdit = e['can_edit'] == true;
    final at = parseDate(e['scheduled_at'])?.toLocal();
    final names = [
      for (final m in ((e['committee'] as List?) ?? const []).cast<Map>()) '${m['name']}',
      ...((e['external'] as List?) ?? const []).map((x) => '$x'),
    ];
    final items = (((e['criteria'] as Map?)?['items'] as List?) ?? const []).cast<Map>();
    final late_ = (e['late_students'] as num?)?.toInt() ?? 0;
    final scored = (e['scored'] as num?)?.toInt() ?? 0;
    return ListView(padding: const EdgeInsets.all(16), children: [
      CardBox(
        stripe: kindStripe('course'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(e['title'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge)),
            CourseExamStatusTag(status),
          ]),
          _line('الدورة', '${(e['circle'] as Map?)?['name'] ?? ''}'),
          _line('النوع', courseExamKinds[e['kind']] ?? ''),
          if (at != null) _line('الموعد', arabicDay(at)),
          _line('اللجنة', names.join('، ')),
          _line('الدرجة', items.length <= 1 ? 'من 100' : items.map((i) => '${i['label']} ${examNumber(i['max'] as num)}').join('، ')),
          _line('الطلاب', '${e['candidates']} · رُصد $scored${scored > 0 ? ' · ناجح ${e['passed']}' : ''}'),
        ]),
      ),
      const SizedBox(height: 14),
      if (status == 'reopened')
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('أُعيد الاختبار إليك. عُد إلى الرصد، وعدّل الدرجات، ثم أرسلها من جديد.', style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        ),
      if (canScore && (status == 'scheduled' || status == 'reopened'))
        PrimaryButton(label: status == 'reopened' ? 'العودة إلى الرصد' : 'بدء الرصد', icon: Icons.edit_note, busy: _busy, onPressed: () => _startScoring(e))
      else if (canScore && status == 'scoring')
        PrimaryButton(label: 'رصد الدرجات', icon: Icons.edit_note, busy: _busy, onPressed: () => context.push('/exam/${widget.id}')),
      if (status == 'scored' || status == 'pending_department')
        const CardBox(
          color: Brand.navyLight,
          child: Text('يعتمد مشرف المركز النتائج، ثم مدير الدورات، فتُطلب شهادات الناجحين.', style: TextStyle(color: Brand.navy)),
        ),
      if (canEdit) ...[
        if (late_ > 0) ...[
          const SizedBox(height: 10),
          OutlineBtn(
            label: 'تحديث المختبَرين (سُجّل $late_ بعد إنشاء الاختبار)',
            icon: Icons.group_add_outlined,
            onPressed: _busy
                ? null
                : () => _run(() => ref.read(apiProvider).refreshCourseExamCandidates(widget.id, (e['circle'] as Map)['id'] as String, _version(e)), 'حُدّث المختبَرون'),
          ),
        ],
        const SizedBox(height: 10),
        OutlineBtn(label: 'تعديل اللجنة', icon: Icons.groups_outlined, onPressed: _busy ? null : () => _edit(e, items: false)),
        const SizedBox(height: 10),
        OutlineBtn(label: 'تعديل الدرجات العظمى', icon: Icons.tune, onPressed: _busy ? null : () => _edit(e, items: true)),
        const SizedBox(height: 10),
        OutlineBtn(label: 'إلغاء الاختبار', icon: Icons.close, onPressed: _busy ? null : () => _cancel(e)),
      ],
    ]);
  }
}

/// «اختبار دورة» جديد: جاهز للرصد مباشرة، بلا خطوة اعتماد (D296)
class CourseExamCreateScreen extends ConsumerWidget {
  const CourseExamCreateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'اختبار دورة جديد', onBack: () => context.pop()),
        Expanded(
          child: ref.watch(syncProvider.select((s) => s.offline))
              ? const AsyncBody.empty('يحتاج اتصالاً: إنشاء الاختبار يتم عبر الإنترنت')
              : CourseExamForm(
                  courses: ref.watch(myCoursesProvider),
                  myId: ref.watch(currentUidProvider),
                  loadStaff: api.courseExamStaff,
                  create: api.createCourseExam,
                  onCreated: (e) {
                    ref.invalidate(courseExamsProvider);
                    showToast(context, 'أُنشئ الاختبار، ابدأ الرصد حين تجهز اللجنة');
                    context.pushReplacement('/course-exam/${e['id']}');
                  },
                ),
        ),
      ]),
    );
  }
}

class CourseExamForm extends StatefulWidget {
  const CourseExamForm({super.key, required this.courses, required this.loadStaff, required this.create, required this.onCreated, this.myId});
  final List<Map<String, dynamic>> courses;
  final String? myId;
  final Future<List<Map<String, dynamic>>> Function(String circleId) loadStaff;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> args) create;
  final ValueChanged<Map<String, dynamic>> onCreated;

  @override
  State<CourseExamForm> createState() => _CourseExamFormState();
}

class _CourseExamFormState extends State<CourseExamForm> {
  final _opId = TeacherApi.newOpId();
  final _title = TextEditingController();
  String? _circle;
  String _kind = 'course_final';
  DateTime? _at;
  bool _split = false;
  List<ExamItemDraft> _items = suggestedExamItems;
  List<Map<String, dynamic>> _staff = const [];
  Set<String> _members = {};
  String _external = '';
  bool _loading = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.courses.length == 1) _pick(widget.courses.first['id'] as String);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick(String? id) async {
    if (id == null) return;
    _circle = id;
    _staff = const [];
    _members = {};
    _loading = true;
    _error = null;
    if (mounted) setState(() {});
    try {
      final staff = await widget.loadStaff(id);
      if (!mounted || _circle != id) return;
      setState(() {
        _staff = staff;
        _members = defaultCommittee(staff, widget.myId);
      });
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _at ?? now, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 1));
    if (d != null && mounted) setState(() => _at = DateTime(d.year, d.month, d.day, 12));
  }

  Future<void> _submit() async {
    final external = parseExternal(_external);
    final missing = [
      if (_title.text.trim().length < 2) 'عنوان الاختبار',
      if (_circle == null) 'الدورة',
      if (_members.isEmpty && external.isEmpty) 'لجنة الاختبار',
    ];
    final error = missing.isNotEmpty ? 'أكمل: ${missing.join('، ')}' : (_split ? examItemsError(_items) : null);
    if (error != null) return setState(() => _error = error);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final e = await widget.create({
        'p_circle': _circle,
        'p_title': _title.text.trim(),
        'p_kind': _kind,
        'p_template_id': null,
        'p_items': examItemsPayload(_split, _items),
        'p_committee': _members.toList(),
        'p_external': external,
        'p_scheduled_at': _at?.toUtc().toIso8601String(),
        'p_client_op_id': _opId,
      });
      if (mounted) widget.onCreated(e);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.courses.isEmpty) return const AsyncBody.empty('لا دورة لك لإنشاء اختبار فيها');
    return ListView(padding: const EdgeInsets.fromLTRB(17, 14, 17, 28), children: [
      _Labeled('الدورة (المسجَّلون فيها الآن)', DropdownButtonFormField<String>(
        key: const ValueKey('exam-course'),
        initialValue: _circle,
        isExpanded: true,
        hint: const Text('اختر الدورة'),
        items: [for (final c in widget.courses) DropdownMenuItem(value: c['id'] as String, child: Text(c['name'] as String? ?? '', overflow: TextOverflow.ellipsis))],
        onChanged: _pick,
      )),
      _Labeled('عنوان الاختبار', TextField(key: const ValueKey('exam-title'), controller: _title, maxLength: 160, decoration: const InputDecoration(counterText: ''))),
      _Labeled('النوع', DropdownButtonFormField<String>(
        initialValue: _kind,
        items: [for (final k in courseExamKinds.entries) DropdownMenuItem(value: k.key, child: Text(k.value))],
        onChanged: (v) => setState(() => _kind = v ?? 'course_final'),
      )),
      _Labeled('موعد الاختبار (اختياري)', OutlineBtn(label: _at == null ? 'اختر اليوم' : arabicDay(_at!), icon: Icons.event, onPressed: _chooseDate)),
      ExamItemsField(split: _split, items: _items, onChanged: (split, items) => setState(() {
            _split = split;
            _items = items;
          })),
      if (_loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
      if (_circle != null && !_loading)
        CommitteeField(staff: _staff, members: _members, external: _external, onChanged: (m, x) => setState(() {
              _members = m;
              _external = x;
            })),
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
      PrimaryButton(label: 'إنشاء الاختبار', icon: Icons.add_circle_outline, busy: _busy, onPressed: _loading ? null : _submit),
    ]);
  }
}

class _Labeled extends StatelessWidget {
  const _Labeled(this.label, this.child);
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
        ]),
      );
}

/// درجة الاختبار: من 100 مباشرة، أو بنود بدرجاتها العظمى مجموعها 100 (spec/120)
class ExamItemsField extends StatelessWidget {
  const ExamItemsField({super.key, required this.split, required this.items, required this.onChanged});
  final bool split;
  final List<ExamItemDraft> items;
  final void Function(bool split, List<ExamItemDraft> items) onChanged;

  void _set(int i, ExamItemDraft v) => onChanged(split, [for (var k = 0; k < items.length; k++) k == i ? v : items[k]]);

  @override
  Widget build(BuildContext context) {
    final total = examItemsTotal(items);
    return _Labeled(
      'درجة الاختبار',
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('درجة من 100')), ButtonSegment(value: true, label: Text('بنود'))],
          selected: {split},
          showSelectedIcon: false,
          onSelectionChanged: (v) => onChanged(v.first, items),
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: Brand.navy,
            selectedForegroundColor: Brand.white,
            foregroundColor: Brand.navy,
            side: const BorderSide(color: Brand.line),
          ),
        ),
        if (split) ...[
          const SizedBox(height: 10),
          for (var i = 0; i < items.length; i++)
            Padding(
              // المفتاح بعدد البنود: حذف بند يعيد بناء الحقول بقيمها
              key: ValueKey('item-${items.length}-$i'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: TextFormField(
                    initialValue: items[i].label,
                    maxLength: 60,
                    decoration: InputDecoration(counterText: '', labelText: 'البند ${i + 1}'),
                    onChanged: (v) => _set(i, (label: v, max: items[i].max)),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 84,
                  child: TextFormField(
                    initialValue: items[i].max,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'الدرجة'),
                    onChanged: (v) => _set(i, (label: items[i].label, max: v)),
                  ),
                ),
                IconButton(
                  tooltip: 'حذف البند',
                  onPressed: items.length <= 1 ? null : () => onChanged(split, [...items]..removeAt(i)),
                  icon: const Icon(Icons.close, color: Brand.navy),
                ),
              ]),
            ),
          Row(children: [
            TextButton.icon(
              onPressed: items.length >= maxExamItems ? null : () => onChanged(split, [...items, (label: '', max: '')]),
              icon: const Icon(Icons.add),
              label: const Text('إضافة بند'),
            ),
            const Spacer(),
            Text('المجموع ${examNumber(total)} من 100', style: TextStyle(color: total == 100 ? StatusColors.ok.fg : StatusColors.bad.fg, fontWeight: FontWeight.w700)),
          ]),
        ],
      ]),
    );
  }
}

/// لجنة اختبار الدورة (spec/119): أصحاب حسابات من أي مركز، وأسماء من خارج الأكاديمية
class CommitteeField extends StatefulWidget {
  const CommitteeField({super.key, required this.staff, required this.members, required this.external, required this.onChanged});
  final List<Map<String, dynamic>> staff;
  final Set<String> members;
  final String external;
  final void Function(Set<String> members, String external) onChanged;

  @override
  State<CommitteeField> createState() => _CommitteeFieldState();
}

class _CommitteeFieldState extends State<CommitteeField> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final shown = filterStaff(widget.staff, _q, widget.members);
    final entries = <Object>[
      for (final g in committeeGroups.entries)
        if (shown.any((s) => s['group'] == g.key)) ...[g.value, ...shown.where((s) => s['group'] == g.key)],
    ];
    return _Labeled(
      'لجنة الاختبار (${widget.members.length})',
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(decoration: const InputDecoration(hintText: 'ابحث بالاسم أو المركز', prefixIcon: Icon(Icons.search)), onChanged: (v) => setState(() => _q = v)),
        const SizedBox(height: 8),
        Container(
          height: 260,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
          child: Material(
            type: MaterialType.transparency,
            child: entries.isEmpty
                ? const Center(child: Text('لا نتائج', style: TextStyle(color: Brand.inkMuted)))
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (_, i) {
                      final x = entries[i];
                      if (x is String) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
                          child: Text(x, style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w700)),
                        );
                      }
                      final s = x as Map<String, dynamic>;
                      final id = s['user_id'] as String;
                      return CheckboxListTile(
                        key: ValueKey('member-$id'),
                        dense: true,
                        activeColor: Brand.navy,
                        title: Text(s['name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                        subtitle: s['group'] == 3 && s['centers'] != null ? Text('${s['centers']}') : null,
                        value: widget.members.contains(id),
                        onChanged: (v) => widget.onChanged(v == true ? {...widget.members, id} : ({...widget.members}..remove(id)), widget.external),
                      );
                    },
                  ),
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          initialValue: widget.external,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'أعضاء بلا حساب (اسم في كل سطر)'),
          onChanged: (v) => widget.onChanged(widget.members, v),
        ),
      ]),
    );
  }
}

/// تعديل اللجنة أو الدرجات العظمى قبل بدء الرصد
class _CourseExamEditScreen extends ConsumerStatefulWidget {
  const _CourseExamEditScreen({required this.exam, required this.items});
  final Map<String, dynamic> exam;
  final bool items;

  @override
  ConsumerState<_CourseExamEditScreen> createState() => _CourseExamEditScreenState();
}

class _CourseExamEditScreenState extends ConsumerState<_CourseExamEditScreen> {
  late final _initial = examItemsOf(widget.exam['criteria'] as Map?);
  late bool _split = _initial.split;
  late List<ExamItemDraft> _items = _initial.items;
  late Set<String> _members = {for (final m in ((widget.exam['committee'] as List?) ?? const []).cast<Map>()) m['user_id'] as String};
  late String _external = ((widget.exam['external'] as List?) ?? const []).join('\n');
  late final Future<List<Map<String, dynamic>>>? _staff =
      widget.items ? null : ref.read(apiProvider).courseExamStaff((widget.exam['circle'] as Map)['id'] as String);
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final external = parseExternal(_external);
    final error = widget.items ? (_split ? examItemsError(_items) : null) : (_members.isEmpty && external.isEmpty ? 'اختر عضواً واحداً على الأقل' : null);
    if (error != null) return setState(() => _error = error);
    setState(() {
      _busy = true;
      _error = null;
    });
    final id = widget.exam['id'] as String;
    final version = (widget.exam['version'] as num).toInt();
    try {
      final api = ref.read(apiProvider);
      if (widget.items) {
        await api.setCourseExamItems(id, version, examItemsPayload(_split, _items));
      } else {
        await api.setCourseExamCommittee(id, version, _members.toList(), external);
      }
      if (!mounted) return;
      showToast(context, 'حُفظ التعديل');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          AppHeader(title: widget.items ? 'الدرجات العظمى' : 'لجنة الاختبار', onBack: () => Navigator.pop(context)),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(17, 14, 17, 28), children: [
              if (widget.items)
                ExamItemsField(split: _split, items: _items, onChanged: (s, i) => setState(() {
                      _split = s;
                      _items = i;
                    }))
              else
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _staff,
                  builder: (_, snap) => snap.hasError
                      ? Text(ApiError.from(snap.error!).message, style: TextStyle(color: StatusColors.bad.fg))
                      : !snap.hasData
                          ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                          : CommitteeField(staff: snap.data!, members: _members, external: _external, onChanged: (m, x) => setState(() {
                                _members = m;
                                _external = x;
                              })),
                ),
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
              PrimaryButton(label: 'حفظ', busy: _busy, onPressed: _save),
            ]),
          ),
        ]),
      );
}
