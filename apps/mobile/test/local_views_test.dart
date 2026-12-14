import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/device.dart';
import 'package:sufaraa_app/data/local_views.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

// F2 (spec/53): العرض من اللقطة مع أثر الطابور، بنفس شكل دوال الخادم.
const circle = 'c1000000-0000-0000-0000-00000000000a';
const s1 = '51000000-0000-0000-0000-000000000001';
const s2 = '51000000-0000-0000-0000-000000000002';

Map<String, dynamic> snapshot(DateTime generated, {List<Map<String, dynamic>> teacherAttendance = const []}) {
  final today = ymd(generated);
  return {
    'generated_at': generated.toUtc().toIso8601String(),
    'today': today,
    'backdate_days': 7,
    'offline_max_days': 14,
    'can_record_past_day': false,
    'teacher_attendance': teacherAttendance,
    'circles': [
      {
        'id': circle,
        'name': 'حلقة أ1',
        'type': 'hifz',
        'center_id': 'c0',
        'teaching': [
          {'valid_from': '2026-01-01', 'valid_to': null},
        ],
        'slots': [
          for (var d = 1; d <= 5; d++) {'weekday': d, 'valid_from': '2026-01-01', 'valid_to': null}, // الإثنين..الجمعة
        ],
        'cancellations': [
          {'work_date': '2026-11-25', 'reason': 'عطلة'},
        ],
        'closed_days': ['2026-11-24'],
        'students': [
          {'student_id': s1, 'name': 'أحمد', 'start_date': '2026-01-01', 'end_date': null, 'open_assignments': []},
          {'student_id': s2, 'name': 'بلال', 'start_date': '2026-11-21', 'end_date': null, 'open_assignments': []},
        ],
        'attendance': [
          {'student_id': s1, 'work_date': '2026-11-20', 'status': 'present', 'note': 'ممتاز', 'version': 3},
        ],
        'work': [
          {'id': 'w1', 'student_id': s1, 'work_date': '2026-11-20', 'kind': 'review', 'quarters': 8, 'version': 2},
        ],
      },
    ],
    'exams': [
      {
        'exam': {'id': 'e1', 'title': 'اختبار الشهر', 'status': 'scoring'},
        'sheet': {
          'exam': {'id': 'e1', 'status': 'scoring'},
          'rows': [
            {'student_id': s1, 'name': 'أحمد', 'result': null},
          ],
        },
      },
    ],
  };
}

int _seq = 0;
OutboxOp op(String type, Map<String, dynamic> payload, {String? circleId, String? date, String status = 'pending'}) => OutboxOp(
      seq: ++_seq,
      opId: 'op$_seq',
      opType: type,
      payload: payload,
      status: status,
      createdAt: DateTime.utc(2026, 11, 20, 9),
      circleId: circleId,
      workDate: date,
    );

void main() {
  test('review marker is isolated by student, circle and date',(){
    final now=DateTime(2026,11,23);
    final snap=snapshot(now)..['can_record_past_day']=true;
    final view=LocalViews(snap,[
      op(OutboxOp.workCreate,{'p_student':s1},status:'rejected',circleId:circle,date:ymd(now)),
      op(OutboxOp.workCreate,{'p_student':s2},status:'invalid',circleId:'other',date:ymd(now)),
      op(OutboxOp.workCreate,{'p_student':s2},status:'conflict',circleId:circle,date:'2026-11-19'),
    ]);
    final rows=view.circleDay(circle,ymd(now),now)['students'] as List;
    expect(rows[0]['sync_review'],true);
    expect(rows[1]['sync_review'],isNull);
  });
  test('offline overlap includes unsent reading in its own program and respects local cancellations', () {
    final snap = snapshot(DateTime.now())..['can_record_past_day'] = true;
    final c = (snap['circles'] as List).first as Map;
    ((c['students'] as List).first as Map)['program'] = 'arabic_reading';
    final pending = op(OutboxOp.workCreate, {'p_student':s1,'p_kind':'reading',
        'p_start_idx':24,'p_end_idx':25,'p_quarters':8},circleId:circle,date:'2026-11-20');
    final views = LocalViews(snap,[pending]);
    expect(views.workHistory(circle,s1,'arabic_reading',pendingOnly:false).single['end_idx'],25);
    expect(views.workHistory(circle,s1,'arabic_reading',pendingOnly:true).single['end_idx'],25);
    expect(views.workHistory(circle,s2,'arabic_reading',pendingOnly:false),isEmpty);
    final cancel = op(OutboxOp.workVoid,{'p_work_op':pending.opId},circleId:circle,date:'2026-11-20');
    expect(LocalViews(snap,[pending,cancel]).workHistory(circle,s1,'arabic_reading',pendingOnly:false),isEmpty);
  });

  final gen = DateTime(2026, 11, 20, 8); // الجمعة
  final now = DateTime(2026, 11, 20, 10);

  test('يومي: الحلقة المستحقة، والإقرار المعلّق يفتح العمل', () {
    final v = LocalViews(snapshot(gen), [op(OutboxOp.teacherAttendance, {'p_work_date': '2026-11-20'}, date: '2026-11-20')]);
    final d = v.teacherDay('2026-11-20', now);
    expect((d['circles'] as List).length, 1);
    expect(d['work_enabled'], true);
    expect((d['attendance'] as Map)['pending'], true);
    expect(d['min_date'], '2026-11-13', reason: 'المرساة − 7 أيام (ف-3)');
  });

  test('يومي: السبت بلا موعد، والإلغاء يظهر في الملغاة', () {
    final v = LocalViews(snapshot(gen), const []);
    expect((v.teacherDay('2026-11-21', now)['circles'] as List), isEmpty);
    final wed = v.teacherDay('2026-11-25', now);
    expect((wed['circles'] as List), isEmpty);
    expect((wed['cancelled_circles'] as List).single['reason'], 'عطلة');
    expect(((v.teacherDay('2026-11-24', now)['circles'] as List).single as Map)['closed'], true);
  });

  test('الحلقة: لا أسماء قبل الإقرار (D54)', () {
    final v = LocalViews(snapshot(gen), const []);
    final d = v.circleDay(circle, '2026-11-20', now);
    expect(d['attendance_required'], true);
    expect(d['students'], isEmpty);
  });

  test('الحلقة: الحضور والأعمال المعلّقة فوق اللقطة، والملاحظة تبقى', () {
    final ops = [
      op(OutboxOp.teacherAttendance, {'p_work_date': '2026-11-23'}, date: '2026-11-23'),
      op(OutboxOp.studentAttendance, {
        'p_circle': circle,
        'p_work_date': '2026-11-23',
        'p_items': [
          {'student_id': s1, 'status': 'late'},
          {'student_id': s2, 'status': 'present', 'note': 'جديد'},
        ],
      }, circleId: circle, date: '2026-11-23'),
      op(OutboxOp.workCreate, {'p_student': s2, 'p_circle': circle, 'p_kind': 'new_memorization', 'p_quarters': 4}, circleId: circle, date: '2026-11-23'),
    ];
    final d = LocalViews(snapshot(gen, teacherAttendance: []), ops).circleDay(circle, '2026-11-23', now);
    final students = (d['students'] as List).cast<Map>();
    expect(students.length, 2, reason: 'بلال مسجَّل من 21');
    expect((students[0]['attendance'] as Map)['status'], 'late');
    expect((students[0]['attendance'] as Map)['pending'], true);
    expect((students[1]['attendance'] as Map)['note'], 'جديد');
    expect(((students[1]['work'] as List).single as Map)['pending'], true);
    expect(((students[1]['work'] as List).single as Map)['op_id'], isNotNull);
  });

  test('إلغاء عمل معلّق يخفيه، والعملية المطبَّقة تبقى في العرض حتى اللقطة التالية', () {
    final snap = snapshot(gen, teacherAttendance: [
      {'work_date': '2026-11-20', 'status': 'present'},
    ]);
    final d = LocalViews(snap, [
      op(OutboxOp.workVoid, {'p_work': 'w1'}, circleId: circle, date: '2026-11-20'),
      op(OutboxOp.studentAttendance, {
        'p_items': [
          {'student_id': s1, 'status': 'absent'},
        ],
      }, circleId: circle, date: '2026-11-20', status: 'applied'),
      op(OutboxOp.studentAttendance, {
        'p_items': [
          {'student_id': s1, 'status': 'excused'},
        ],
      }, circleId: circle, date: '2026-11-20', status: 'rejected'),
    ]).circleDay(circle, '2026-11-20', now);
    final s = (d['students'] as List).cast<Map>().first;
    expect(s['work'], isEmpty);
    expect((s['attendance'] as Map)['status'], 'absent', reason: 'المرفوض لا يظهر أثره');
    expect((s['attendance'] as Map)['note'], 'ممتاز', reason: 'الملاحظة من اللقطة تبقى');
  });

  test('مسح حضور اليوم (ضغطة ثانية على الحالة): يُزال من اللقطة، وما يُسجَّل بعده يظهر', () {
    final snap = snapshot(gen, teacherAttendance: [
      {'work_date': '2026-11-20', 'status': 'present'},
    ]);
    final clear = op(OutboxOp.studentAttendanceClear, {'p_circle': circle, 'p_work_date': '2026-11-20', 'p_students': [s1]},
        circleId: circle, date: '2026-11-20');
    final s = (LocalViews(snap, [clear]).circleDay(circle, '2026-11-20', now)['students'] as List).cast<Map>().first;
    expect(s['attendance'], isNull);
    final again = op(OutboxOp.studentAttendance, {
      'p_items': [
        {'student_id': s1, 'status': 'absent'},
      ],
    }, circleId: circle, date: '2026-11-20');
    final s2v = (LocalViews(snap, [clear, again]).circleDay(circle, '2026-11-20', now)['students'] as List).cast<Map>().first;
    expect((s2v['attendance'] as Map)['status'], 'absent');
  });

  test('إلغاء عمل أُنشئ على الجهاز وأُرسل يخفيه فوراً (مطبَّقاً أو قيد الإرسال)', () {
    final snap = snapshot(gen, teacherAttendance: [
      {'work_date': '2026-11-20', 'status': 'present'},
    ]);
    final create = op(OutboxOp.workCreate, {'p_student': s1, 'p_kind': 'new_memorization', 'p_quarters': 2},
        circleId: circle, date: '2026-11-20', status: 'applied');
    // مطبَّق: الإلغاء يحمل معرّف الخادم ومعرّف عملية الإنشاء
    final applied = LocalViews(snap, [
      create,
      op(OutboxOp.workVoid, {'p_work': 'srv1', 'p_work_op': create.opId}, circleId: circle, date: '2026-11-20'),
    ]).circleDay(circle, '2026-11-20', now);
    final w1 = ((applied['students'] as List).cast<Map>().first['work'] as List).cast<Map>();
    expect(w1.where((w) => w['op_id'] == create.opId), isEmpty);
    // قيد الإرسال: الإلغاء بلا p_work بعد
    final inFlight = LocalViews(snap, [
      create,
      op(OutboxOp.workVoid, {'p_work_op': create.opId}, circleId: circle, date: '2026-11-20'),
    ]).circleDay(circle, '2026-11-20', now);
    final w2 = ((inFlight['students'] as List).cast<Map>().first['work'] as List).cast<Map>();
    expect(w2.where((w) => w['op_id'] == create.opId), isEmpty);
    expect(w2.map((w) => w['id']), ['w1'], reason: 'عمل الخادم الآخر باقٍ');
  });

  test('تعديل عمل معلّق يظهر فوراً فوق عمل الخادم وفوق العمل المُنشأ على الجهاز', () {
    final snap = snapshot(gen, teacherAttendance: [
      {'work_date': '2026-11-20', 'status': 'present'},
    ]);
    final create = op(OutboxOp.workCreate, {'p_student': s1, 'p_kind': 'new_memorization', 'p_quarters': 2, 'p_start_idx': 1, 'p_end_idx': 5, 'p_note': 'أ'},
        circleId: circle, date: '2026-11-20', status: 'applied');
    final d = LocalViews(snap, [
      create,
      op(OutboxOp.workUpdate, {'p_work': 'w1', 'p_quarters': 4, 'p_start_idx': 8, 'p_end_idx': 20, 'p_clear_position': false, 'p_note': 'ممتاز', 'p_expected_version': 2},
          circleId: circle, date: '2026-11-20'),
      op(OutboxOp.workUpdate, {'p_work_op': create.opId, 'p_quarters': 6, 'p_start_idx': null, 'p_end_idx': null, 'p_clear_position': true, 'p_note': ''},
          circleId: circle, date: '2026-11-20'),
    ]).circleDay(circle, '2026-11-20', now);
    final works = ((d['students'] as List).cast<Map>().first['work'] as List).cast<Map>();
    final srv = works.firstWhere((w) => w['id'] == 'w1');
    expect([srv['quarters'], srv['start_idx'], srv['end_idx'], srv['note'], srv['pending']], [4, 8, 20, 'ممتاز', true]);
    final dev = works.firstWhere((w) => w['op_id'] == create.opId);
    expect([dev['quarters'], dev['start_idx'], dev['end_idx'], dev['note'], dev['pending']], [6, null, null, null, true]);
  });

  test('تعديل مطبَّق: يبقى ظاهراً بإصداره الجديد حتى اللقطة التالية، والمرفوض لا أثر له', () {
    final snap = snapshot(gen, teacherAttendance: [
      {'work_date': '2026-11-20', 'status': 'present'},
    ]);
    final applied = OutboxOp(
      seq: ++_seq,
      opId: 'upd$_seq',
      opType: OutboxOp.workUpdate,
      payload: const {'p_work': 'w1', 'p_quarters': 12, 'p_note': null},
      status: 'applied',
      createdAt: DateTime.utc(2026, 11, 20, 9),
      circleId: circle,
      workDate: '2026-11-20',
      result: const {'status': 'applied', 'row': {'id': 'w1', 'version': 3}},
    );
    final w = (((LocalViews(snap, [applied]).circleDay(circle, '2026-11-20', now)['students'] as List).cast<Map>().first['work'] as List)
        .cast<Map>()).single;
    expect([w['quarters'], w['version'], w['pending']], [12, 3, false]);
    final day = LocalViews(snap, [op(OutboxOp.workUpdate, {'p_work': 'w1', 'p_quarters': 12}, circleId: circle, date: '2026-11-20', status: 'rejected')])
        .circleDay(circle, '2026-11-20', now);
    final r = ((day['students'] as List).cast<Map>().first['work'] as List).cast<Map>().single;
    expect(r['quarters'], 8);
  });

  test('تعديلات متتالية تُطبَّق بالترتيب: الملاحظة null تبقي ما كتبه التعديل السابق', () {
    final snap = snapshot(gen, teacherAttendance: [
      {'work_date': '2026-11-20', 'status': 'present'},
    ]);
    final d = LocalViews(snap, [
      op(OutboxOp.workUpdate, {'p_work': 'w1', 'p_quarters': 4, 'p_note': 'الأول'}, circleId: circle, date: '2026-11-20'),
      op(OutboxOp.workUpdate, {'p_work': 'w1', 'p_quarters': 6, 'p_note': null, 'p_after_op': 'x'}, circleId: circle, date: '2026-11-20'),
    ]).circleDay(circle, '2026-11-20', now);
    final w = ((d['students'] as List).cast<Map>().first['work'] as List).cast<Map>().single;
    expect([w['quarters'], w['note']], [6, 'الأول']);
  });

  test('بعد 14 يوماً دون اتصال: الإدخال مقفل والبيانات باقية (D25)', () {
    final v = LocalViews(snapshot(gen), const []);
    final later = gen.add(const Duration(days: 14, hours: 1));
    expect(v.teacherDay(ymd(later), later)['locked'], true);
    expect(v.teacherDay(ymd(later), later)['work_enabled'], false);
    expect(v.locked(gen.add(const Duration(days: 3))), false);
  });

  test('الإصدارات المقروءة للتعارض (ف-4)', () {
    final v = LocalViews(snapshot(gen), const []);
    expect(v.attendanceVersion(circle, '2026-11-20', s1), 3);
    expect(v.attendanceVersion(circle, '2026-11-20', s2), isNull);
    expect(v.workVersion('w1'), 2);
  });

  test('ورقة الاختبار: الدرجة المعلّقة فوق اللقطة، والمرصود يشملها (ف-6)', () {
    final v = LocalViews(snapshot(gen), [
      op(OutboxOp.examScores, {
        'p_exam': 'e1',
        'p_items': [
          {'student_id': s1, 'scores': {'all': 90}},
        ],
      }),
    ]);
    final r = ((v.examSheet('e1')!['rows'] as List).single as Map)['result'] as Map;
    expect(r['pending'], true);
    expect(v.examsToScore().single['scored'], 1);
  });

  test('حلقة سُحبت من المعلم: رسالة واضحة', () {
    expect(() => LocalViews(snapshot(gen), const []).circleDay('x', '2026-11-20', now), throwsA(isA<MissingCircle>()));
  });

  test('مهلة إعادة المحاولة: تتضاعف بحد 10 دقائق (07 §2)', () {
    expect(backoff(1).inSeconds, 2);
    expect(backoff(5).inSeconds, 32);
    expect(backoff(15).inSeconds, 600);
  });

  test('رسالة التوقيع كما في الخادم (sync-push.ts)، والتوقيع يُتحقق منه', () async {
    final msg = utf8.decode(await signedMessage('a', 'b', '{}'));
    expect(msg, 'a\nb\n44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a');
    final algo = Ed25519();
    final pair = await algo.newKeyPair();
    final sig = await algo.sign(await signedMessage('a', 'b', '{}'), keyPair: pair);
    expect(await algo.verify(await signedMessage('a', 'b', '{}'), signature: sig), true);
    expect(await algo.verify(await signedMessage('a', 'b', '{"x":1}'), signature: sig), false);
  });
}
