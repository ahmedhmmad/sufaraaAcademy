import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_views.dart';
import '../data/outbox_op.dart';
import 'local_store.dart';
import 'providers.dart';
import 'work_void.dart';
import 'sync.dart';

/// الحفظ دون اتصال (spec/53): كل حفظ يُكتب في الطابور أولاً فيظهر فوراً «بانتظار الإرسال»، ثم يُرسل عند الاتصال.
/// الحمولة بأسماء معاملات الدوال الحالية نفسها (apply_sync_ops توزّعها عليها)، والتاريخ صريح دائماً لأن الإرسال قد يتأخر أياماً.
/// معرّف العملية هو معرّف الإدخال نفسه (p_client_op_id) فلا يتكرر السجل (M2).
class OfflineActions {
  OfflineActions(this.ref);
  final Ref ref;

  Future<LocalStore> get _store async {
    final s = await ref.read(storeProvider.future);
    if (s == null) throw StateError('no store');
    return s;
  }

  Future<LocalViews> get _views => ref.read(localViewsProvider.future);

  Future<void> _done() => ref.read(syncProvider.notifier).afterLocalChange();

  /// إقرار المعلم بحضوره لليوم (D54).
  Future<void> acknowledgeDay(String date) async {
    final store = await _store;
    final exists = (await store.ops()).any((o) => o.opType == OutboxOp.teacherAttendance && o.workDate == date && o.affectsView);
    if (!exists) {
      final id = LocalStore.newOpId();
      await store.enqueue(OutboxOp.teacherAttendance, {'p_client_op_id': id, 'p_work_date': date}, workDate: date, opId: id);
    }
    await _done();
  }

  /// حضور طلاب (والملاحظة في الدورة). الإصدار المقروء من اللقطة لكل طالب: تعديل غيرك بعده يعود تعارضاً (ف-4).
  /// [missed]: «لم يحفظ / لم يراجع» (D185)؛ null يبقي المحفوظ.
  Future<String> saveAttendance(String circleId, String date, List<({String studentId, String status, String? note, bool withNote})> items,
      {bool deferSync = false, List<String>? missed, bool withActivity = false, String? activity}) async {
    final store = await _store;
    final views = await _views;
    final id = await store.enqueueAttendance(circleId, date, [
      for (final i in items)
        {
          'student_id': i.studentId,
          'status': i.status,
          if (i.withNote) 'note': i.note,
          'missed': ?missed,
          // D246: النشاط (null يزيله)؛ وبلا المفتاح يبقى المحفوظ
          if (withActivity) 'activity': activity,
          'base_version': ?views.attendanceVersion(circleId, date, i.studentId),
        },
    ]);
    if (!deferSync) await _done();
    return id;
  }

  /// مسح حضور طلاب في اليوم (ضغطة ثانية على حالتهم، طلب المالك 2026-12-08): على الجهاز فوراً ويُرسل عند الاتصال.
  Future<void> clearAttendance(String circleId, String date, List<String> studentIds) async {
    final store = await _store;
    final views = await _views;
    final recorded = {for (final s in studentIds) if (views.attendanceVersion(circleId, date, s) != null) s};
    await store.clearAttendance(circleId, date, studentIds, recorded: recorded);
    await _done();
  }

  /// spec/101 (D245): حضور الأسبوع في الحلقة الأسبوعية، الأسبوع المنتهي بـ[weekEnd]. معرّف العملية يمنع التكرار عند الرفع.
  Future<void> saveWeeklyAttendance(String circleId, String weekEnd, List<({String studentId, int present, int absent})> items) async {
    final store = await _store;
    final views = await _views;
    final id = LocalStore.newOpId();
    await store.enqueue(
      OutboxOp.weeklyAttendance,
      {
        'p_circle': circleId,
        'p_week_end': weekEnd,
        'p_client_op_id': id,
        'p_items': [
          for (final i in items)
            {
              'student_id': i.studentId,
              'days_present': i.present,
              'days_absent': i.absent,
              'base_version': ?views.weeklyVersion(circleId, weekEnd, i.studentId),
            },
        ],
      },
      circleId: circleId,
      workDate: weekEnd,
      opId: id,
    );
    await _done();
  }

  /// D296: أسبوع الدورة كاملاً (record_course_week). حفظ ثانٍ للأسبوع نفسه قبل إرسال الأول يستبدل حمولته، وبعد إرساله يُصفّ بعده.
  Future<void> saveCourseWeek({
    required String circleId,
    required String weekEnd,
    required String lessons,
    required int? surah,
    required int sessions,
    required List<({String studentId, int present, int absent, String? note})> items,
  }) async {
    final store = await _store;
    final views = await _views;
    final prev = views.courseWeekOps(circleId, weekEnd).lastOrNull;
    Map<String, dynamic> payload({required int? base, required bool chained}) => {
          'p_circle': circleId,
          'p_week_end': weekEnd,
          'p_lessons': lessons.trim(),
          'p_surah': surah,
          'p_sessions': sessions,
          'p_base_version': base,
          'p_items': [
            for (final i in items)
              {
                'student_id': i.studentId,
                'days_present': i.present,
                'days_absent': i.absent,
                'note': i.note,
                // بعد حفظ سابق لم تصل لقطته: إصدار الأسبوع وحده يحرس التعارض
                if (!chained) 'base_version': ?views.weeklyVersion(circleId, weekEnd, i.studentId),
              },
          ],
        };
    final fresh = payload(base: views.courseWeekVersion(circleId, weekEnd), chained: false);
    if (prev == null) {
      await store.enqueue(OutboxOp.courseWeek, fresh, circleId: circleId, workDate: weekEnd);
    } else {
      // يبقى إصدار الأساس كما قرأه الحفظ السابق، فهو ما سيراه الخادم أولاً
      final merged = {...payload(base: null, chained: true), 'p_base_version': prev.payload['p_base_version']};
      if (!await store.rewriteUnsent(prev.opId, merged)) {
        await store.enqueue(OutboxOp.courseWeek, payload(base: nextCourseWeekVersion(prev), chained: true), circleId: circleId, workDate: weekEnd);
      }
    }
    await _done();
  }

  /// D243: تغيير حالة تسجيل طالب في حلقة المعلم، مباشرة دون موافقة (يُبلَّغ المشرف من الخادم).
  /// [expectedReturn] للإجازة المؤقتة فقط (أقل من شهر، ويتحقق الخادم).
  Future<void> setEnrollmentState({
    required String circleId,
    required String enrollmentId,
    required String state,
    String? pauseReason,
    String? expectedReturn,
    required String reason,
  }) async {
    final store = await _store;
    await store.enqueue(
      OutboxOp.enrollmentState,
      {
        'p_enrollment': enrollmentId,
        'p_state': state,
        'p_pause_reason': pauseReason,
        'p_expected_return': expectedReturn,
        'p_reason': reason,
      },
      circleId: circleId,
    );
    await _done();
  }

  /// D246: نشاط للحلقة. [present] من شهده و[absent] الباقون (للعرض على الجهاز؛ الخادم يحسبهم بنفسه).
  Future<void> saveCircleActivity(String circleId, String date, String text, List<String> present, List<String> absent) async {
    final store = await _store;
    final id = LocalStore.newOpId();
    await store.enqueue(
      OutboxOp.circleActivity,
      {'p_circle': circleId, 'p_work_date': date, 'p_text': text, 'p_students': present, 'p_absent': absent, 'p_client_op_id': id},
      circleId: circleId,
      workDate: date,
      opId: id,
    );
    await _done();
  }

  Future<String> createWork({
    bool deferSync = false,
    required String circleId,
    required String date,
    required String studentId,
    required String kind,
    required double quarters,
    int? startIdx,
    int? endIdx,
    String? note,
    String? fulfills,
  }) async {
    final store = await _store;
    final id = LocalStore.newOpId();
    await store.enqueue(
      OutboxOp.workCreate,
      {
        'p_student': studentId,
        'p_circle': circleId,
        'p_work_date': date,
        'p_kind': kind,
        'p_quarters': quarters,
        'p_start_idx': startIdx,
        'p_end_idx': endIdx,
        'p_note': (note == null || note.trim().isEmpty) ? null : note.trim(),
        'p_fulfills': fulfills,
        'p_client_op_id': id,
      },
      circleId: circleId,
      workDate: date,
      opId: id,
    );
    if (!deferSync) await _done();
    return id;
  }

  /// إلغاء عمل: ما زال على الجهاز ولم يُرسل يُحذف من الطابور، وإلا يُرسل الإلغاء بالإصدار المقروء.
  /// العمل المُنشأ على الجهاز وقد أُرسل (مطبَّقاً أو قيد الإرسال) يُلغى بعملية تحمل p_work_op، ويُحلّ معرّفه قبل الإرسال.
  /// يعيد false إن لم يبقَ ما يُلغى.
  Future<bool> voidWork(Map<String, dynamic> w, String reason, String circleId, String date) async {
    final store = await _store;
    final pendingOp = w['op_id'] as String?;
    Map<String, dynamic> payload;
    if (pendingOp != null) {
      final create = await store.op(pendingOp);
      if (create == null) return false;
      final p = deviceWorkVoidPayload(create, reason);
      if (p == null && await store.cancelUnsent(pendingOp)) {
        await _done();
        return true;
      }
      // أُرسل بين القراءة والحذف: يُلغى كالعمل قيد الإرسال
      payload = p ?? {'p_reason': reason, 'p_work_op': pendingOp};
    } else {
      payload = {'p_work': w['id'], 'p_reason': reason, 'p_expected_version': (w['version'] as num?)?.toInt()};
    }
    // تعديل في الطابور لم يُطبَّق: لم يُرسل فيُحذف، وإلا يُسلسَل الإلغاء بعده
    final prev = await _queuedUpdate(store, pendingOp, w['id']);
    final chain = chainWorkVoid(payload, prev);
    if (chain.cancel == null || await store.cancelUnsent(chain.cancel!)) {
      payload = chain.payload;
    } else {
      payload = {...payload, 'p_after_op': prev!.opId}; // أُرسل بين القراءة والحذف
    }
    await store.enqueue(OutboxOp.workVoid, payload, circleId: circleId, workDate: date);
    await _done();
    return true;
  }

  /// آخر تعديل للعمل نفسه ما زال في الطابور (لم يُطبَّق): بعملية إنشائه على الجهاز، أو بمعرّف الخادم.
  Future<OutboxOp?> _queuedUpdate(LocalStore store, String? createOp, Object? workId) async {
    OutboxOp? prev;
    for (final o in await store.ops(statuses: ['pending', 'needs_attention'])) {
      final same = o.opType == OutboxOp.workUpdate && (createOp != null ? o.payload['p_work_op'] == createOp : o.payload['p_work'] == workId);
      if (same && (prev == null || o.seq > prev.seq)) prev = o;
    }
    return prev;
  }

  /// تعديل عمل مرصود (update_work): إنشاء لم يُرسل قط تُعاد كتابة حمولته، وإلا يُصفّ work.update
  /// (بمعرّف الخادم وإصداره، أو بـ p_work_op ويُحلّ قبل الإرسال كالإلغاء). وتعديل سابق لم يُرسل للعمل نفسه يُستبدل.
  /// يعيد false إن لم يبقَ ما يُعدَّل.
  Future<bool> updateWork(Map<String, dynamic> w, WorkEdit edit, String circleId, String date) async {
    final store = await _store;
    final opId = w['op_id'] as String?;
    var create = opId == null ? null : await store.op(opId);
    if (opId != null && create == null) return false;
    var plan = planWorkUpdate(w, create, edit);
    if (plan is UpdateRewriteCreate) {
      if (await store.rewriteUnsent(opId!, plan.payload)) {
        await _done();
        return true;
      }
      // أُرسل بين القراءة والكتابة: يُعدَّل كالعمل قيد الإرسال
      create = await store.op(opId);
      plan = create == null ? null : planWorkUpdate(w, create, edit);
    }
    if (plan is! UpdateEnqueue) return false;
    // آخر تعديل للعمل نفسه ما زال في الطابور (لم يُطبَّق): يُدمج فيه إن لم يُرسل، وإلا يُسلسَل بعده
    final prev = await _queuedUpdate(store, opId, plan.payload['p_work']);
    final chain = chainWorkUpdate(plan.payload, prev);
    if (chain.mergeInto != null && await store.rewriteUnsent(chain.mergeInto!, chain.payload)) {
      await _done();
      return true;
    }
    // أُرسل السابق بين القراءة والدمج: يُسلسَل بعده
    final payload = chain.mergeInto != null ? ({...plan.payload, 'p_after_op': prev!.opId}) : chain.payload;
    await store.enqueue(OutboxOp.workUpdate, payload, circleId: circleId, workDate: date);
    await _done();
    return true;
  }

  /// درجات مختبَر واحد (D10، ف-6).
  Future<void> submitExamScore(String examId, Map<String, dynamic> item) async {
    final store = await _store;
    final views = await _views;
    final id = LocalStore.newOpId();
    await store.enqueue(
      OutboxOp.examScores,
      {
        'p_exam': examId,
        'p_items': [
          {
            ...item,
            'client_op_id': id,
            'base_version': ?views.examResultVersion(examId, item['student_id'] as String),
          },
        ],
      },
      opId: id,
    );
    await _done();
  }

  /// تعارض (ف-4): «إبقاء ما في الخادم» يغلق العملية، و«إرسال قيمتي» ينشئ عملية جديدة بإصدار اللقطة الحالية.
  Future<void> keepServer(OutboxOp op) => dismiss(op);

  Future<void> resendMine(OutboxOp op) async {
    final store = await _store;
    final views = await _views;
    final id = LocalStore.newOpId();
    final p = Map<String, dynamic>.of(op.payload);
    switch (op.opType) {
      case OutboxOp.studentAttendance:
        p['p_items'] = [
          for (final it in ((p['p_items'] as List?) ?? const []).cast<Map>())
            {
              ...(Map<String, dynamic>.of(it.cast<String, dynamic>())..remove('base_version')),
              'base_version': ?views.attendanceVersion(op.circleId!, op.workDate!, it['student_id'] as String),
            },
        ];
      case OutboxOp.weeklyAttendance:
        p['p_items'] = [
          for (final it in ((p['p_items'] as List?) ?? const []).cast<Map>())
            {
              ...(Map<String, dynamic>.of(it.cast<String, dynamic>())..remove('base_version')),
              'base_version': ?views.weeklyVersion(op.circleId!, op.workDate!, it['student_id'] as String),
            },
        ];
      case OutboxOp.courseWeek:
        p['p_base_version'] = views.courseWeekVersion(op.circleId!, op.workDate!);
        p['p_items'] = [
          for (final it in ((p['p_items'] as List?) ?? const []).cast<Map>())
            {
              ...(Map<String, dynamic>.of(it.cast<String, dynamic>())..remove('base_version')),
              'base_version': ?views.weeklyVersion(op.circleId!, op.workDate!, it['student_id'] as String),
            },
        ];
      case OutboxOp.workVoid || OutboxOp.workUpdate:
        if (p['p_work'] is String) p['p_expected_version'] = views.workVersion(p['p_work'] as String);
      case OutboxOp.examScores:
        p['p_items'] = [
          for (final it in ((p['p_items'] as List?) ?? const []).cast<Map>())
            {
              ...(Map<String, dynamic>.of(it.cast<String, dynamic>())..remove('base_version')),
              'client_op_id': id,
              'base_version': ?views.examResultVersion(p['p_exam'] as String, it['student_id'] as String),
            },
        ];
    }
    if (p.containsKey('p_client_op_id')) p['p_client_op_id'] = id;
    await store.enqueue(op.opType, p, circleId: op.circleId, workDate: op.workDate, opId: id);
    await store.dismiss(op.opId);
    // إلغاء أو تعديل ينتظر الإنشاء (أو التعديل) القديم يُعاد صفّه بعد الإنشاء الجديد (FIFO)، فلا يعود عمل ألغاه المعلم
    if (op.opType == OutboxOp.workCreate || op.opType == OutboxOp.workUpdate) {
      for (final v in await store.ops(statuses: ['pending', 'needs_attention'])) {
        if (dependsOn(v, op.opId)) {
          await store.enqueue(v.opType, repoint(v.payload, op.opId, id), circleId: v.circleId, workDate: v.workDate);
          await store.dismiss(v.opId);
        }
      }
    }
    await _done();
  }

  /// المعلم اطّلع على المرفوض أو غير الصالح: يُخفى من الجهاز (نسخة المرفوض في الخادم يراها المشرف).
  Future<void> dismiss(OutboxOp op) async {
    await (await _store).dismiss(op.opId);
    await _done();
  }

  Future<void> retry(OutboxOp op) async {
    await (await _store).retryNow(op.opId);
    await _done();
  }
}

/// إصدار سجل الأسبوع بعد تطبيق [op]: من إيصال الخادم، وإلا المتوقع (1 للجديد، والأساس + 1 للتعديل)
int nextCourseWeekVersion(OutboxOp op) =>
    ((op.result?['row'] as Map?)?['version'] as num?)?.toInt() ?? ((op.payload['p_base_version'] as num?)?.toInt() ?? 0) + 1;

final offlineActionsProvider = Provider<OfflineActions>(OfflineActions.new);
