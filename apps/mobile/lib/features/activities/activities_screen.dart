import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../shell/top_bar.dart' show SoftCard, PageTitle;

/// «أنشطة الحلقة» (D141، spec/67 ر-ب): المعلم يُعِدّ نشاطاً أو تكريماً ويرسله لمشرف المركز ليعتمده،
/// وبعد الموعد يقرّ بالتنفيذ. الدوال والصلاحيات نفسها في الويب؛ الاعتماد من مشرف المركز.
const activityKinds = {
  'honor': 'حفل تكريم',
  'competition': 'مسابقة',
  'trip': 'رحلة',
  'lecture': 'محاضرة أو درس',
  'open_day': 'يوم مفتوح',
  'other': 'نشاط آخر',
};

const activityStatus = {
  'draft': 'مسودة',
  'submitted': 'بانتظار اعتماد المشرف',
  'approved': 'معتمدة',
  'returned': 'مُعادة للتعديل',
  'rejected': 'مرفوضة',
  'done_teacher': 'أقررتَ بالتنفيذ',
  'done': 'منفَّذة',
  'not_done': 'لم تُنفَّذ',
  'cancelled': 'ملغاة',
};

final myActivitiesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final api = ref.watch(apiProvider);
  final circles = await api.myCircles();
  final all = <Map<String, dynamic>>[];
  for (final c in circles) {
    for (final a in (await api.listActivities(c['id'] as String)).cast<Map<String, dynamic>>()) {
      all.add({...a, 'circle': c['name'], 'circle_id': c['id']});
    }
  }
  all.sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
  return all;
});

final activityProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => ref.watch(apiProvider).getActivity(id));

Color _tone(String s) => switch (s) {
      'done' || 'approved' => StatusColors.ok.fg,
      'returned' || 'submitted' => StatusColors.warn.fg,
      'rejected' || 'not_done' => StatusColors.bad.fg,
      _ => Brand.inkMuted,
    };

class ActivitiesScreen extends ConsumerWidget {
  const ActivitiesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(myActivitiesProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: const Text('أنشطة الحلقة', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/activities/new');
          ref.invalidate(myActivitiesProvider);
        },
        backgroundColor: Brand.gold,
        foregroundColor: Brand.navy,
        icon: const Icon(Icons.add),
        label: const Text('نشاط جديد', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(myActivitiesProvider)),
        data: (list) => RefreshIndicator(
          color: Brand.gold,
          onRefresh: () async => ref.refresh(myActivitiesProvider.future),
          child: ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 96), children: [
            const PageTitle(kicker: 'الأنشطة والإنجازات', title: 'أنشطة الحلقة', description: 'تكريم ومسابقات ورحلات، باعتماد مشرف المركز'),
            if (list.isEmpty)
              const Padding(padding: EdgeInsets.all(32), child: Text('لا أنشطة بعد. اضغط «نشاط جديد».', textAlign: TextAlign.center, style: TextStyle(color: Brand.inkMuted))),
            for (final a in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SoftCard(
                  onTap: () async {
                    await context.push('/activities/${a['id']}');
                    ref.invalidate(myActivitiesProvider);
                  },
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${a['title']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 15)),
                        const SizedBox(height: 3),
                        Text('${a['kind_ar']} · ${a['circle']} · ${a['date']}${((a['honorees'] as num?) ?? 0) > 0 ? ' · ${a['honorees']} مكرَّم' : ''}',
                            style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
                      ]),
                    ),
                    Text(activityStatus['${a['status']}'] ?? '${a['status']}', style: TextStyle(color: _tone('${a['status']}'), fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class ActivityDetailScreen extends ConsumerStatefulWidget {
  const ActivityDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<ActivityDetailScreen> createState() => _ActivityDetailState();
}

class _ActivityDetailState extends ConsumerState<ActivityDetailScreen> {
  bool _busy = false;

  Future<void> _do(Future<Object?> Function() fn, String ok) async {
    setState(() => _busy = true);
    try {
      await fn();
      ref.invalidate(activityProvider(widget.id));
      if (mounted) showToast(context, ok);
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _ask(String title, {bool number = false}) async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, maxLines: number ? 1 : 3, keyboardType: number ? TextInputType.number : TextInputType.multiline),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('تأكيد')),
        ],
      ),
    );
    c.dispose();
    return (r == null || r.isEmpty) ? null : r;
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(activityProvider(widget.id));
    final api = ref.read(apiProvider);
    return Scaffold(
      appBar: AppBar(backgroundColor: Brand.paper, surfaceTintColor: Brand.paper, title: const Text('النشاط', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800))),
      body: data.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(activityProvider(widget.id))),
        data: (a) {
          final status = '${a['status']}';
          final v = (a['version'] as num).toInt();
          final id = widget.id;
          final honorees = (a['honorees'] as List? ?? const []).cast<Map>();
          final canEdit = status == 'draft' || status == 'returned';
          final due = status == 'approved';
          Widget line(String k, String? val) => (val == null || val.isEmpty)
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '$k : ', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
                    TextSpan(text: val, style: const TextStyle(color: Brand.navy)),
                  ])),
                );
          return ListView(padding: const EdgeInsets.all(17), children: [
            SoftCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${a['title']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 18)),
                const SizedBox(height: 4),
                Text(activityStatus[status] ?? status, style: TextStyle(color: _tone(status), fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                line('النوع', a['kind_ar'] as String?),
                line('الحلقة', (a['circle'] as Map?)?['name'] as String?),
                line('التاريخ', a['date'] as String?),
                line('الوقت', a['time_from'] == null ? null : 'من ${hhmm('${a['time_from']}')}${a['time_to'] == null ? '' : ' إلى ${hhmm('${a['time_to']}')}'}'),
                line('المكان', a['place'] as String?),
                line('الاحتياجات', a['needs'] as String?),
                line('التفاصيل', a['details'] as String?),
                line('ملاحظة المشرف', a['decision_note'] as String?),
                line('تقرير التنفيذ', a['teacher_report'] as String?),
                line('سبب عدم التنفيذ', a['close_reason'] as String?),
              ]),
            ),
            if (honorees.isNotEmpty) ...[
              const SizedBox(height: 12),
              SoftCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('المكرَّمون', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
                  for (final h in honorees)
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text('${h['name']} — ${h['reason']}', style: const TextStyle(color: Brand.navy))),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            if (canEdit) ...[
              PrimaryButton(label: 'إرسال للاعتماد', icon: Icons.send, busy: _busy, onPressed: () => _do(() => api.submitActivity(id, v), 'أُرسل لمشرف المركز')),
              const SizedBox(height: 10),
              OutlineBtn(
                label: 'تعديل',
                icon: Icons.edit_outlined,
                onPressed: () async {
                  await context.push('/activities/$id/edit');
                  ref.invalidate(activityProvider(id));
                },
              ),
            ],
            if (due) ...[
              PrimaryButton(
                label: 'إقرار بالتنفيذ',
                icon: Icons.task_alt,
                busy: _busy,
                onPressed: () async {
                  final report = await _ask('ملاحظة عن التنفيذ');
                  if (report == null) return;
                  final n = await _ask('عدد الحضور', number: true);
                  final count = int.tryParse(n ?? '');
                  if (count == null) return;
                  await _do(() => api.reportActivityDone(id, report, count, v), 'سُجّل إقرارك بالتنفيذ');
                },
              ),
              const SizedBox(height: 10),
              OutlineBtn(
                label: 'لم يُنفَّذ',
                icon: Icons.cancel_outlined,
                onPressed: () async {
                  final reason = await _ask('سبب عدم التنفيذ');
                  if (reason == null) return;
                  await _do(() => api.markActivityNotDone(id, reason, v), 'سُجّل أنه لم يُنفَّذ');
                },
              ),
            ],
          ]);
        },
      ),
    );
  }
}

class ActivityFormScreen extends ConsumerStatefulWidget {
  const ActivityFormScreen({super.key, this.id});
  final String? id;

  @override
  ConsumerState<ActivityFormScreen> createState() => _ActivityFormState();
}

class _ActivityFormState extends ConsumerState<ActivityFormScreen> {
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _place = TextEditingController();
  final _needs = TextEditingController();
  String _kind = 'honor';
  String? _circle;
  DateTime _date = DateTime.now();
  TimeOfDay? _from, _to;
  int? _version;
  List<Map<String, dynamic>> _circles = const [];
  List<Map<String, dynamic>> _students = const [];
  final _reasons = <String, TextEditingController>{}; // المكرَّمون: الطالب ← سبب التكريم
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_title, _details, _place, _needs, ..._reasons.values]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _t(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  static String _d(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  static TimeOfDay? _parse(Object? s) {
    final p = '$s'.split(':');
    return p.length < 2 ? null : TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  Future<void> _load() async {
    final api = ref.read(apiProvider);
    try {
      _circles = await api.myCircles();
      if (widget.id != null) {
        final a = await api.getActivity(widget.id!);
        _title.text = '${a['title']}';
        _details.text = '${a['details'] ?? ''}';
        _place.text = '${a['place'] ?? ''}';
        _needs.text = '${a['needs'] ?? ''}';
        _kind = '${a['kind']}';
        _circle = '${(a['circle'] as Map)['id']}';
        _date = DateTime.parse('${a['date']}');
        _from = a['time_from'] == null ? null : _parse(a['time_from']);
        _to = a['time_to'] == null ? null : _parse(a['time_to']);
        _version = (a['version'] as num).toInt();
        _students = await api.circleStudents(_circle!);
        for (final h in (a['honorees'] as List).cast<Map>()) {
          _reasons['${h['student_id']}'] = TextEditingController(text: '${h['reason']}');
        }
      } else if (_circles.length == 1) {
        _circle = _circles.first['id'] as String;
        _students = await api.circleStudents(_circle!);
      }
    } catch (e) {
      _error = ApiError.from(e).message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_circle == null || _title.text.trim().length < 2) {
      setState(() => _error = 'اختر الحلقة واكتب عنواناً');
      return;
    }
    if (_reasons.values.any((c) => c.text.trim().isEmpty)) {
      setState(() => _error = 'اكتب سبب التكريم لكل مكرَّم أو أزله');
      return;
    }
    final honorees = [
      for (final e in _reasons.entries) {'student_id': e.key, 'reason': e.value.text.trim()},
    ];
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiProvider);
      final a = await api.saveActivity({
        'p_id': widget.id,
        'p_circle': _circle,
        'p_kind': _kind,
        'p_title': _title.text.trim(),
        'p_details': _details.text.trim(),
        'p_date': _d(_date),
        'p_time_from': _from == null ? null : _t(_from!),
        'p_time_to': _to == null ? null : _t(_to!),
        'p_place': _place.text.trim(),
        'p_needs': _needs.text.trim(),
        'p_expected': _version,
      });
      await api.setActivityHonorees('${a['id']}', honorees, (a['version'] as num).toInt());
      if (!mounted) return;
      showToast(context, 'حُفظت المسودة؛ أرسلها للاعتماد من صفحة النشاط');
      context.pop();
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    Widget label(String t) => Padding(padding: const EdgeInsets.only(bottom: 5), child: Text(t, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700, fontSize: 13)));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: Text(widget.id == null ? 'نشاط جديد' : 'تعديل النشاط', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: _loading
          ? const AsyncBody.loading()
          : ListView(padding: const EdgeInsets.all(17), children: [
              label('الحلقة'),
              DropdownButtonFormField<String>(
                initialValue: _circle,
                items: [for (final c in _circles) DropdownMenuItem(value: c['id'] as String, child: Text('${c['name']}'))],
                onChanged: widget.id != null
                    ? null
                    : (v) async {
                        setState(() => _circle = v);
                        final s = await ref.read(apiProvider).circleStudents(v!);
                        if (mounted) {
                          setState(() {
                          _students = s;
                          for (final c in _reasons.values) {
                            c.dispose();
                          }
                          _reasons.clear();
                        });
                        }
                      },
              ),
              gap,
              label('نوع النشاط'),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                items: [for (final e in activityKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _kind = v!),
              ),
              gap,
              label('العنوان'),
              TextField(controller: _title, maxLength: 120),
              label('التاريخ'),
              OutlinedButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime.now().subtract(const Duration(days: 1)),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (d != null) setState(() => _date = d);
                },
                child: Text(_d(_date)),
              ),
              gap,
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final t = await showTimePicker(context: context, initialTime: _from ?? const TimeOfDay(hour: 16, minute: 0));
                      if (t != null) setState(() => _from = t);
                    },
                    child: Text(_from == null ? 'من الساعة' : 'من ${_t(_from!)}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final t = await showTimePicker(context: context, initialTime: _to ?? const TimeOfDay(hour: 18, minute: 0));
                      if (t != null) setState(() => _to = t);
                    },
                    child: Text(_to == null ? 'إلى الساعة' : 'إلى ${_t(_to!)}'),
                  ),
                ),
              ]),
              gap,
              label('المكان'),
              TextField(controller: _place, maxLength: 120),
              label('الاحتياجات أو التكلفة (اختياري)'),
              TextField(controller: _needs, maxLength: 500),
              label('التفاصيل'),
              TextField(controller: _details, maxLines: 3, maxLength: 1000),
              gap,
              const Text('المكرَّمون وسبب كل منهم', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final s in _students)
                Builder(builder: (_) {
                  final sid = '${s['student_id']}';
                  final on = _reasons.containsKey(sid);
                  return Column(children: [
                    CheckboxListTile(
                      value: on,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${s['name']}'),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _reasons[sid] = TextEditingController();
                        } else {
                          _reasons.remove(sid)?.dispose();
                        }
                      }),
                    ),
                    if (on) TextField(controller: _reasons[sid], decoration: const InputDecoration(hintText: 'سبب التكريم'), maxLength: 200),
                  ]);
                }),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg))),
              const SizedBox(height: 14),
              PrimaryButton(label: 'حفظ المسودة', busy: _busy, onPressed: _save),
            ]),
    );
  }
}
