import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/identity.dart' show nationalIdToUsername;
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../core/quran.dart';
import '../../core/texts.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../circles/open_circle_screen.dart' show openCircleOptionsProvider;
import 'course_students.dart';
import 'existing_student_enroll.dart';
import 'student_screen.dart' show appStudentProvider;

/// نموذج المعلم لإضافة طالب في حلقته أو تعديله (D147، D148، D153؛ نقلٌ لـ TeacherStudentForm في الويب، D158 م-ب):
/// الاسم، والبرنامج الرئيسي والفرعي، وبيانات الحساب، والرقمان، وخطة الشهر، وحقول نموذج الطلاب، واتجاه الحفظ (D78).
/// الإضافة: إنشاء الحساب (Admin API بحلقة المعلم) ثم التسجيل في الحلقة ثم الحفظ؛ والتعديل: الحفظ وحده. يحتاج اتصالاً.
const _delivery = {'in_person': 'وجاهي', 'online': 'إلكتروني'};
const _ahkam = {
  'arabic_reading': 'قراءة عربية',
  'qualifying': 'تأهيلية',
  'advanced': 'عليا',
  'sanad_qualification': 'تأهيل سند',
  'sanad': 'سند',
  'qiraat': 'قراءات',
};

final formOptionsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(apiProvider).formOptions());

class StudentFormScreen extends ConsumerWidget {
  const StudentFormScreen({super.key, this.studentId, this.circleId});
  final String? studentId;

  /// D297: الحلقة أو الدورة محددة مسبقاً، فلا يُسأل عنها
  final String? circleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opts = ref.watch(formOptionsProvider);
    final student = studentId == null ? null : ref.watch(appStudentProvider(studentId!));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: Text(studentId == null ? 'إضافة طلاب' : 'تعديل بيانات الطالب', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: opts.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(formOptionsProvider)),
        data: (o) {
          if (student == null) return AddStudentBody(options: o, circleId: circleId);
          return student.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(appStudentProvider(studentId!))),
            data: (s) => _Form(options: o, student: s),
          );
        },
      ),
    );
  }
}

/// «إضافة طالب» (D147 + D186): طالب جديد بالنموذج، أو طالب مسجَّل سابقاً في المركز بلا حلقة (بالهوية).
/// وبلا حلقة: افتتاح حلقة تحفيظ أولاً لمن له الصلاحية.
/// وللدورة شاشتها [CourseStudentsView]، ومن له أكثر من حلقة ودورة يختار أولاً (D297).
class AddStudentBody extends ConsumerStatefulWidget {
  const AddStudentBody({super.key, required this.options, this.circleId});
  final Map<String, dynamic> options;
  final String? circleId;

  @override
  ConsumerState<AddStudentBody> createState() => _AddStudentState();
}

class _AddStudentState extends ConsumerState<AddStudentBody> {
  bool _existing = false;
  late String? _chosen = widget.circleId;

  @override
  Widget build(BuildContext context) {
    final all = (widget.options['circles'] as List).cast<Map<String, dynamic>>();
    final one = all.where((c) => c['id'] == _chosen).firstOrNull ?? (all.length == 1 ? all.first : null);
    if (_chosen != null && all.isNotEmpty && one?['id'] != _chosen) return const AsyncBody.empty('هذه الدورة ليست من دوراتك الآن.');
    if (one?['type'] == 'course') return CourseStudentsView(circle: one!, options: widget.options);
    if (one == null && all.any((c) => c['type'] == 'course')) {
      final finished = ref.watch(finishedCoursesProvider).value ?? const <String>{};
      return ListView(padding: const EdgeInsets.all(17), children: [
        const Text('إلى أي حلقة أو دورة؟', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 18)),
        const SizedBox(height: 12),
        for (final c in all.where((c) => !finished.contains(c['id'])))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CardBox(
              stripe: kindStripe(c['type'] as String),
              onTap: () => setState(() => _chosen = c['id'] as String),
              child: Row(children: [
                Expanded(child: Text(c['name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 16))),
                KindTag(c['type'] as String),
              ]),
            ),
          ),
      ]);
    }
    final circles = one == null ? all : [one];
    final options = {...widget.options, 'circles': circles};
    if (circles.isEmpty) {
      final canOpen = ref.watch(openCircleOptionsProvider).value?.isNotEmpty ?? false;
      return ListView(padding: const EdgeInsets.all(17), children: [
        const Text('ليست لك حلقة بعد. افتتح حلقة تحفيظ ثم أضف طلابها.', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 16),
        if (canOpen) PrimaryButton(label: 'افتتاح حلقة تحفيظ', icon: Icons.add_circle_outline, onPressed: () => context.pushReplacement('/open-circle')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(17, 8, 17, 4),
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('طالب جديد'), icon: Icon(Icons.person_add_alt)),
            ButtonSegment(value: true, label: Text('طالب مسجَّل سابقاً'), icon: Icon(Icons.badge_outlined)),
          ],
          selected: {_existing},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _existing = v.first),
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: Brand.navy,
            selectedForegroundColor: Brand.white,
            foregroundColor: Brand.navy,
            side: const BorderSide(color: Brand.line),
          ),
        ),
      ),
      Expanded(
        child: _existing
            ? ListView(padding: const EdgeInsets.fromLTRB(17, 12, 17, 28), children: [
                ExistingStudentEnroll(circles: circles, hifzPrograms: (options['hifz_programs'] as List).cast<Map<String, dynamic>>()),
              ])
            : _Form(options: options),
      ),
    ]);
  }
}

/// دورات المعلم المنتهية (spec/116)؛ فارغة عند تعذّر القراءة، فتبقى كل دوراته ظاهرة.
final finishedCoursesProvider = FutureProvider.autoDispose<Set<String>>((ref) async {
  try {
    return {for (final s in await ref.watch(apiProvider).courseStates()) if (s['state'] == 'finished') s['circle_id'] as String};
  } catch (_) {
    return const {};
  }
});

/// «طلاب الدورة» (D297): شاشة واحدة لدورة محددة: المسجَّلون الآن، وثلاث طرق للإضافة، بلا أي قائمة دورات.
class CourseStudentsView extends ConsumerStatefulWidget {
  const CourseStudentsView({super.key, required this.circle, required this.options});
  final Map<String, dynamic> circle;
  final Map<String, dynamic> options;

  @override
  ConsumerState<CourseStudentsView> createState() => _CourseStudentsViewState();
}

class _CourseStudentsViewState extends ConsumerState<CourseStudentsView> {
  String _way = 'center';

  /// يتغيّر بعد كل طالب جديد، فيعود النموذج فارغاً للذي بعده
  int _form = 0;

  @override
  Widget build(BuildContext context) {
    final id = widget.circle['id'] as String;
    final name = widget.circle['name'] as String? ?? '';
    final enrolled = (ref.watch(appStudentsProvider).value ?? const []).where((s) => s['circle_id'] == id).map((s) => s['name'] as String? ?? '').toList()..sort();
    final header = [
      CardBox(
        stripe: kindStripe('course'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('المسجَّلون في الدورة: ${enrolled.length}', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          Text(enrolled.isEmpty ? 'لم يُسجَّل أحد بعد. أضف الطلاب من الأسفل.' : enrolled.join('، '), style: const TextStyle(color: Brand.navy)),
        ]),
      ),
      const SizedBox(height: 14),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'center', label: Text('من المركز')),
          ButtonSegment(value: 'new', label: Text('طالب جديد')),
          ButtonSegment(value: 'other', label: Text('مركز آخر')),
        ],
        selected: {_way},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() => _way = v.first),
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: Brand.navy,
          selectedForegroundColor: Brand.white,
          foregroundColor: Brand.navy,
          side: const BorderSide(color: Brand.line),
        ),
      ),
      const SizedBox(height: 14),
    ];
    if (_way == 'new') {
      return _Form(
        key: ValueKey('course-new-$_form'),
        options: {...widget.options, 'circles': [widget.circle]},
        header: header,
        onCreated: () => setState(() => _form++),
      );
    }
    return ListView(padding: const EdgeInsets.fromLTRB(17, 12, 17, 28), children: [
      ...header,
      if (_way == 'center')
        CourseStudentPicker(circleId: id, circleName: name)
      else
        ExistingStudentEnroll(circles: [widget.circle], hifzPrograms: const []),
    ]);
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({super.key, required this.options, this.student, this.header = const [], this.onCreated});

  /// ما فوق الحقول، وما يلي إنشاء الطالب بدل فتح ملفه (شاشة «طلاب الدورة»)
  final List<Widget> header;
  final VoidCallback? onCreated;
  final Map<String, dynamic> options;
  final Map<String, dynamic>? student;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final List<Map<String, dynamic>> _circles = (widget.options['circles'] as List).cast<Map<String, dynamic>>();
  late final List<Map<String, dynamic>> _hifz = (widget.options['hifz_programs'] as List).cast<Map<String, dynamic>>();
  late final List<Map<String, dynamic>> _courses = (widget.options['course_programs'] as List).cast<Map<String, dynamic>>();

  Map<String, dynamic>? get _st => widget.student?['student'] as Map<String, dynamic>?;
  Map<String, dynamic> get _d => (widget.student?['details'] as Map?)?.cast<String, dynamic>() ?? const {};
  Map<String, dynamic>? get _en => (widget.student?['enrollments'] as List?)
      ?.cast<Map<String, dynamic>>()
      .where((e) => _circles.any((c) => c['id'] == e['circle_id']))
      .firstOrNull;
  /// حلقات المعلم ودوراته التي فيها الطالب
  List<Map<String, dynamic>> get _taught {
    final ids = ((widget.student?['enrollments'] as List?) ?? const []).map((e) => (e as Map)['circle_id']).toSet();
    return _circles.where((c) => ids.contains(c['id'])).toList();
  }

  Map<String, dynamic>? get _plan => (widget.student?['plan'] as Map?)?.cast<String, dynamic>();
  bool get _edit => widget.student != null;

  late final _name = TextEditingController(text: _st?['name'] as String? ?? '');
  late final _login = TextEditingController();
  late final _nid = TextEditingController();
  late final _wa = TextEditingController();
  late final _gp = TextEditingController();
  late final _juz = TextEditingController(text: _d['memorized_juz']?.toString() ?? '');
  late final _planPages = TextEditingController(text: _d['month_plan'] == null ? '' : pagesOf(_d['month_plan'] as num));
  late String? _gender = _st?['gender'] as String?;
  late String? _circleId = _en?['circle_id'] as String? ?? (_circles.isEmpty ? null : _circles.first['id'] as String);
  late String? _program = _en?['program'] as String? ?? (_hifz.isEmpty ? null : _hifz.first['code'] as String);
  late String? _courseProgram = _en?['course_program_id'] as String?;
  late String? _deliveryMode = _d['delivery_mode'] as String?;
  late String? _birth = _d['birth_date'] as String?;
  late String? _start = _en?['start_date'] as String?;
  late final Set<String> _ahkamSet = {...((_d['ahkam_courses'] as List?) ?? const []).map((e) => '$e')};
  late String _direction = _plan?['direction'] == 'desc' ? 'desc' : 'asc';
  late int _startJuz = (_plan?['start_juz'] as num?)?.toInt() ?? 1;
  /// آخر موضع وصله (D173): السورة من القائمة والآية بالرقم
  late final QuranPos? _lastPos = (_plan?['last_idx'] as num?) == null ? null : Quran.instance.positionOf((_plan!['last_idx'] as num).toInt());
  late int? _lastSurah = _lastPos?.surah.number;
  late final _lastAyah = TextEditingController(text: _lastPos?.ayah.toString() ?? '');
  bool _busy = false;
  String? _error;
  ({String id, String login, String password})? _pending;

  /// D238: اعتماد رقم الهوية اسماً للدخول لطالب قائم باسم قديم (الافتراضي مفعَّل)
  bool _switchLogin = true;
  String _typedId = '';
  bool get _canSwitch {
    final u = nationalIdToUsername(_typedId);
    return _edit && u != null && u != (_st?['username'] as String?) && _st?['pending_identity'] != true;
  }

  Map<String, dynamic>? get _circle => _circles.where((c) => c['id'] == _circleId).firstOrNull;
  bool get _showDirection =>
      _edit && _plan != null && _circle?['type'] == 'hifz' && (_hifz.where((p) => p['code'] == _program).firstOrNull?['measure'] ?? 'quran') != 'book';

  @override
  void dispose() {
    for (final c in [_name, _login, _nid, _wa, _gp, _juz, _planPages, _lastAyah]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    final api = ref.read(apiProvider);
    final wa = normalizePhone(_wa.text);
    if (!wa.ok) return setState(() => _error = 'رقم الطالب غير صالح: $phoneHint');
    final gp = normalizePhone(_gp.text);
    if (!gp.ok) return setState(() => _error = 'رقم ولي الأمر غير صالح: $phoneHint');
    final planRaw = _planPages.text.trim();
    final planQ = planRaw.isEmpty ? null : pagesToQuarters(planRaw);
    if (planRaw.isNotEmpty && (planQ == null || planQ != planQ.truncate())) {
      return setState(() => _error = 'خطة الشهر عدد صفحات بمضاعفات الربع (مثل 20 أو 12.5)');
    }
    final circle = _circle;
    if (circle == null) return setState(() => _error = 'اختر الحلقة');
    if (_name.text.trim().length < 2) return setState(() => _error = 'اكتب اسم الطالب');
    if (_gender == null) return setState(() => _error = 'اختر الجنس');
    final juzRaw = _juz.text.trim();
    if (juzRaw.isNotEmpty && !RegExp(r'^([0-9]|[12][0-9]|30)$').hasMatch(juzRaw)) return setState(() => _error = 'عدد الأجزاء التي يحفظها من 0 إلى 30');
    final nid = _nid.text.trim();
    // D238: التسجيل الجديد برقم الهوية وحده، وهو اسم الدخول
    final newLogin = nationalIdToUsername(nid);
    if (!_edit && _pending == null && newLogin == null) {
      return setState(() => _error = 'رقم الهوية مطلوب: أرقام وحروف لاتينية فقط (4 إلى 30 خانة)، وهو اسم دخول الطالب');
    }
    String? switchedTo;
    if (nid.isNotEmpty && !RegExp(r'^[0-9A-Za-z\s\-_.]{4,30}$').hasMatch(nid)) {
      return setState(() => _error = 'رقم الهوية غير صالح: أرقام وحروف لاتينية فقط (4 إلى 30 خانة)');
    }
    // آخر موضع (D173): الآية ضمن عدد آيات السورة المختارة
    int? lastIdx;
    if (_showDirection && _lastSurah != null) {
      lastIdx = Quran.instance.index(_lastSurah!, int.tryParse(_lastAyah.text.trim()) ?? 0);
      if (lastIdx == null) {
        final s = Quran.instance.surahs[_lastSurah! - 1];
        return setState(() => _error = 'آخر موضع: رقم الآية في سورة ${s.name} من 1 إلى ${s.count}');
      }
    }
    final hifz = circle['type'] == 'hifz';
    final program = hifz ? _program : null;
    final courseProgram = hifz ? null : _courseProgram;

    Future<void> save(String id) async {
      await api.teacherSaveStudent({
        'p_student': id,
        'p_full_name': _name.text.trim(),
        'p_gender': _gender,
        'p_program': program,
        'p_course_program': courseProgram,
        'p_whatsapp': wa.value,
        'p_guardian_phone': gp.value,
        'p_plan_quarters': planQ?.toInt(),
        'p_birth_date': _birth != null && _birth != _d['birth_date'] ? _birth : null,
        'p_delivery_mode': _deliveryMode,
        'p_memorized_juz': juzRaw.isEmpty ? null : int.parse(juzRaw),
        'p_ahkam': _ahkamSet.toList(),
        'p_start_date': _start != null && _start != _en?['start_date'] ? _start : null,
      });
      if (nid.isNotEmpty) {
        final r = await api.saveNationalId(id, nid, switchLogin: _canSwitch && _switchLogin);
        switchedTo = (r['switched'] as Map?)?['username'] as String?;
      }
      // الحفظ والاتجاه (D173، يعدّل D78): يُرسل ما تغيّر منها فقط، والخادم يعيد اشتقاق الإتمامات
      final plan = _plan;
      if (plan != null && _showDirection && plan['locked'] != true) {
        final planChanged = _startJuz != plan['start_juz'] || _direction != plan['direction'];
        final posChanged = lastIdx != null && lastIdx != (plan['last_idx'] as num?)?.toInt();
        if (planChanged || posChanged) {
          await api.saveStudentProgress(id,
              direction: planChanged ? _direction : null, startJuz: planChanged ? _startJuz : null, lastIdx: posChanged ? lastIdx : null);
        }
      }
    }

    setState(() => _busy = true);
    try {
      if (_edit) {
        final id = _st!['id'] as String;
        await save(id);
        ref.invalidate(appStudentProvider(id));
        ref.invalidate(appStudentsProvider);
        if (mounted) {
          showToast(context, switchedTo == null ? 'حُفظت بيانات الطالب' : 'حُفظت البيانات، واسم دخول الطالب الآن: $switchedTo (كلمة مروره كما هي)');
          context.pop();
        }
        return;
      }
      final login = newLogin ?? _pending?.login ?? '';
      // حساب أُنشئ وتعذّر تسجيله أو حفظه: الإعادة تكمل عليه ولا تنشئ حساباً ثانياً
      var pending = _pending;
      if (pending == null) {
        final made = await api.createStudentAccount(
          fullName: _name.text.trim(),
          centerId: circle['center'] as String,
          circleId: circle['id'] as String,
          username: login,
          gender: _gender!,
        );
        final id = made['student_id'] as String?;
        if (id == null) throw _FormError('تعذّر إنشاء ملف الطالب');
        pending = (id: id, login: login, password: made['temporary_password'] as String? ?? '');
        setState(() => _pending = pending);
      }
      // برنامج لا تقدّمه الحلقة بعد يُضاف إليها عند الحفظ (teacher_save_student)، فالتسجيل بالافتراضي
      try {
        final offered = ((circle['programs'] as List?) ?? const []).contains(program);
        await api.enrollStudent(pending.id, circle['id'] as String, offered ? program : null);
      } on ApiError catch (e) {
        if (e.code != 'conflict') rethrow;
      }
      await save(pending.id);
      ref.invalidate(appStudentsProvider);
      if (!mounted) return;
      final done = pending;
      setState(() => _pending = null);
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('أُنشئ حساب الطالب'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('سلّم الطالب أو ولي أمره بيانات الدخول، ويغيّر كلمة المرور عند أول دخول.', style: TextStyle(color: Brand.inkMuted)),
            const SizedBox(height: 12),
            _Cred(label: 'اسم الدخول', value: done.login),
            _Cred(label: 'كلمة المرور المؤقتة', value: done.password),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تم'))],
        ),
      );
      if (!mounted) return;
      if (widget.onCreated != null) {
        unawaited(ref.read(syncProvider.notifier).syncNow(force: true));
        return widget.onCreated!();
      }
      context.pushReplacement('/student/${done.id}');
    } on _FormError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate(String? current, ValueChanged<String> set) async {
    final init = DateTime.tryParse(current ?? '') ?? DateTime(2012);
    final d = await showDatePicker(context: context, firstDate: DateTime(1940), lastDate: DateTime.now().add(const Duration(days: 60)), initialDate: init);
    if (d != null) set('${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
  }

  @override
  Widget build(BuildContext context) {
    final circle = _circle;
    final course = circle?['type'] == 'course';
    final birthHidden = _d['birth_set'] == true && _birth == null;
    final locked = _plan?['locked'] == true;
    // D297: معلم الدورة لا يرى قسماً ولا دورة يختارها، ولا حقول التحفيظ (مسؤولية معلم التحفيظ)؛ وقيمها تبقى كما هي
    final courseOnly = _edit ? _taught.isNotEmpty && _taught.every((c) => c['type'] == 'course') : course;
    return ListView(padding: EdgeInsets.fromLTRB(17, widget.header.isEmpty ? 8 : 12, 17, 28), children: [
      ...widget.header,
      _F('اسم الطالب', TextField(controller: _name)),
      _F('الجنس', _drop<String>(_gender, {'m': 'ذكر', 'f': 'أنثى'}, (v) => setState(() => _gender = v))),
      if (!_edit && _circles.length > 1)
        _F('الحلقة', _drop<String>(_circleId, {for (final c in _circles) c['id'] as String: c['name'] as String}, (v) => setState(() => _circleId = v))),
      if (!courseOnly) _F('البرنامج الرئيسي', _ReadOnly(circle == null ? '—' : (course ? 'قسم الدورات' : 'قسم التحفيظ'))),
      if (!courseOnly) _F(
        'البرنامج الفرعي',
        course
            ? _drop<String?>(_courseProgram, {null: 'دورة الحلقة', for (final p in _courses) p['id'] as String: p['name'] as String}, (v) => setState(() => _courseProgram = v))
            : _drop<String>(_program, {for (final p in _hifz) p['code'] as String: p['name'] as String}, (v) => setState(() => _program = v)),
      ),
      if (_edit || _pending != null) _F('اسم الدخول', _ReadOnly(_st?['username'] as String? ?? _pending?.login ?? '—', ltr: true)),
      _F('رقم الهوية', TextField(
          controller: _nid,
          textDirection: TextDirection.ltr,
          onChanged: (v) => setState(() => _typedId = v),
          decoration: InputDecoration(hintText: _d['national_id'] as String?, hintTextDirection: TextDirection.ltr))),
      if (_canSwitch)
        CheckboxListTile(
          value: _switchLogin,
          onChanged: (v) => setState(() => _switchLogin = v ?? true),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('اعتماد رقم الهوية اسماً للدخول بدل «${_st?['username'] ?? ''}» (تبقى كلمة المرور، ويتوقف الاسم القديم)'),
        ),
      _F(
        'تاريخ الميلاد',
        _DateField(value: birthHidden ? '••••-••-••' : _birth, onTap: () => _pickDate(_birth, (v) => setState(() => _birth = v))),
      ),
      _F('رقم الطالب', TextField(controller: _wa, textDirection: TextDirection.ltr, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: _hint('whatsapp'), hintTextDirection: TextDirection.ltr))),
      _F('رقم ولي الأمر', TextField(controller: _gp, textDirection: TextDirection.ltr, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: _hint('guardian_phone'), hintTextDirection: TextDirection.ltr))),
      if (!courseOnly) _F('نظام التسميع', _drop<String>(_deliveryMode, _delivery, (v) => setState(() => _deliveryMode = v))),
      if (!courseOnly) _F('عدد الأجزاء التي يحفظها', TextField(controller: _juz, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly])),
      _F(courseOnly ? 'تاريخ الالتحاق بالدورة' : 'تاريخ الالتحاق بالحلقة', _DateField(value: _start, onTap: () => _pickDate(_start, (v) => setState(() => _start = v)))),
      if (_showDirection) ...[
        _F(
          'اتجاه الحفظ',
          _drop<String>(_direction, const {'asc': 'تنازلي (من سورة الفاتحة نزولاً)', 'desc': 'تصاعدي (من سورة الناس صعوداً)'},
              locked ? null : (v) => setState(() {
                    _direction = v ?? 'asc';
                    // جزء البداية يتبع الطرف الجديد إن كان على الطرف الآخر، وغيره يبقى كما اختاره المعلم
                    if (_direction == 'desc' && _startJuz == 1) {
                      _startJuz = 30;
                    } else if (_direction == 'asc' && _startJuz == 30) {
                      _startJuz = 1;
                    }
                  })),
        ),
        _F('جزء البداية', _drop<int>(_startJuz, {for (var j = 1; j <= 30; j++) j: 'الجزء $j'}, locked ? null : (v) => setState(() => _startJuz = v ?? 1))),
        _F('آخر سورة وصلها', _drop<int?>(_lastSurah, {null: '— لم يُحدَّد —', for (final s in Quran.instance.surahsFor(_direction)) s.number: '${s.number}. ${s.name}'},
            locked ? null : (v) => setState(() => _lastSurah = v))),
        if (_lastSurah != null)
          _F('آخر آية وصلها', TextField(controller: _lastAyah, enabled: !locked, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly])),
        if (locked)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('تعديل الحفظ غير متاح لك (من «الصلاحيات»)', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
          ),
      ],
      if (!courseOnly) _F('خطة الشهر (صفحات)', TextField(controller: _planPages, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
      const Text('الدورات الحاصل عليها', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in _ahkam.entries)
          FilterChip(
            label: Text(e.value),
            selected: _ahkamSet.contains(e.key),
            onSelected: (v) => setState(() => v ? _ahkamSet.add(e.key) : _ahkamSet.remove(e.key)),
            selectedColor: Brand.goldSoft,
            checkmarkColor: Brand.goldText,
            side: BorderSide(color: _ahkamSet.contains(e.key) ? Brand.gold : Brand.line),
            backgroundColor: Brand.white,
          ),
      ]),
      if (_error != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: StatusColors.bad.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: StatusColors.bad.bd)),
          child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        ),
      ],
      const SizedBox(height: 18),
      PrimaryButton(label: _edit ? 'حفظ' : 'إضافة الطالب', busy: _busy, onPressed: _submit),
    ]);
  }

  String? _hint(String key) {
    final full = _d[key] as String?;
    final last4 = _d['${key}_last4'] as String?;
    return full == null && last4 == null ? null : phoneShow(full, last4);
  }

  Widget _drop<T>(T? value, Map<T, String> items, ValueChanged<T?>? onChanged) => DropdownButtonFormField<T>(
        key: ValueKey('$value-${items.length}'),
        initialValue: items.containsKey(value) ? value : null,
        isExpanded: true,
        hint: const Text('اختر'),
        items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
        onChanged: onChanged,
      );
}

class _FormError implements Exception {
  _FormError(this.message);
  final String message;
}

/// تسمية الحقل بالذهبي الداكن فوق قيمته (CLAUDE.md)
class _F extends StatelessWidget {
  const _F(this.label, this.child);
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
        ]),
      );
}

class _ReadOnly extends StatelessWidget {
  const _ReadOnly(this.value, {this.ltr = false});
  final String value;
  final bool ltr;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
        child: Text(value, textDirection: ltr ? TextDirection.ltr : null, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
      );
}

class _DateField extends StatelessWidget {
  const _DateField({required this.value, required this.onTap});
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
          child: Row(children: [
            Expanded(child: Text(value ?? 'اختر التاريخ', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: TextStyle(color: value == null ? Brand.inkMuted : Brand.navy))),
            const SizedBox(width: 8),
            const Icon(Icons.calendar_today_outlined, size: 18, color: Brand.goldText),
          ]),
        ),
      );
}

class _Cred extends StatelessWidget {
  const _Cred({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Expanded(child: SelectableText(value, textDirection: TextDirection.ltr, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800))),
          IconButton(
            tooltip: 'نسخ',
            onPressed: () => Clipboard.setData(ClipboardData(text: value)),
            icon: const Icon(Icons.copy, size: 18, color: Brand.navy),
          ),
        ]),
      );
}
