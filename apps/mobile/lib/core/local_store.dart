import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../data/outbox_op.dart';
import 'attendance_tap.dart' show planAttendanceClear;

/// المخزن المحلي لكل مستخدم (07 §1، spec/53 §2.1): ملف SQLite مشفر بـ SQLCipher باسم `user_<id>.db`،
/// ومفتاحه العشوائي (256 بت) في التخزين الآمن. لا يفتح التطبيق إلا قاعدة المستخدم الداخل.
/// - `kv`: آخر لقطة (snapshot) وبيانات المزامنة.
/// - `outbox`: العمليات بترتيبها؛ لا تُحذف إلا بعد إيصال الخادم وتحديث اللقطة، أو بقرار المستخدم بعد عرضها.
class LocalStore {
  LocalStore._(this.userId, this._db);

  final String userId;
  final Database _db;
  // Keep only IDs, scoped to the current signed-in store. Snapshot cleanup
  // may remove the applied row before the save screen checks its receipt.
  final _recentlyApplied = <String>{};
  bool wasApplied(String id) => _recentlyApplied.contains(id);
  static const _uuid = Uuid();
  static const _secure = FlutterSecureStorage();

  static String newOpId() => _uuid.v4();
  static String _keyName(String uid) => 'dbkey_$uid';
  static Future<String> _path(String uid) async => p.join(await getDatabasesPath(), 'user_$uid.db');

  static Future<LocalStore> open(String uid) async {
    var key = await _secure.read(key: _keyName(uid));
    if (key == null) {
      final r = Random.secure();
      key = base64Encode(List<int>.generate(32, (_) => r.nextInt(256)));
      await _secure.write(key: _keyName(uid), value: key);
    }
    final db = await openDatabase(
      await _path(uid),
      password: key,
      version: 1,
      onCreate: (db, _) async {
        await db.execute('create table kv (k text primary key, v text not null)');
        await db.execute('''
          create table outbox (
            seq integer primary key autoincrement,
            op_id text not null unique,
            op_type text not null,
            payload text not null,
            circle_id text,
            work_date text,
            created_at text not null,
            status text not null,
            attempts integer not null default 0,
            next_attempt_at text,
            last_error text,
            result text,
            applied_at text
          )''');
      },
    );
    return LocalStore._(uid, db);
  }

  Future<void> close() => _db.close();

  /// محو قاعدة المستخدم ومفتاحها: عند إلغاء الجهاز فقط (07 §6)، لا عند الخروج.
  static Future<void> destroy(String uid) async {
    await deleteDatabase(await _path(uid));
    await _secure.delete(key: _keyName(uid));
  }

  /// عدد العمليات المعلّقة لمستخدمين آخرين على هذا الجهاز (العدد فقط، دون تفاصيل: 07 §6).
  static Future<int> othersPending(String uid) async {
    final dir = Directory(await getDatabasesPath());
    if (!await dir.exists()) return 0;
    var n = 0;
    await for (final f in dir.list()) {
      final name = p.basename(f.path);
      final m = RegExp(r'^user_(.+)\.db$').firstMatch(name);
      if (m == null || m.group(1) == uid) continue;
      final key = await _secure.read(key: _keyName(m.group(1)!));
      if (key == null) continue;
      try {
        final db = await openDatabase(f.path, password: key, readOnly: true);
        n += Sqflite.firstIntValue(await db.rawQuery("select count(*) from outbox where status in ('pending', 'needs_attention', 'conflict')")) ?? 0;
        await db.close();
      } catch (_) {}
    }
    return n;
  }

  // ===== اللقطة =====
  // Scoped to this user's encrypted store. Invalidate on every snapshot mutation.
  Future<Map<String, dynamic>?>? _reading;
  Future<Map<String, dynamic>?> snapshot() => _reading ??= _readSnapshot();
  Future<Map<String, dynamic>?> _readSnapshot() async {
    try {
      return await _decodeSnapshot();
    } catch (_) {
      _reading = null;
      rethrow;
    }
  }
  Future<Map<String, dynamic>?> _decodeSnapshot() async {
    final r = await _db.query('kv', where: 'k = ?', whereArgs: ['snapshot']);
    if (r.isEmpty) return null;
    return (jsonDecode(r.first['v'] as String) as Map).cast<String, dynamic>();
  }

  /// تُستبدل اللقطة، وتُزال العمليات المطبَّقة التي تحويها اللقطة الجديدة (applied_at ≤ generated_at).
  Future<void> saveSnapshot(Map<String, dynamic> snap) async {
    await _db.transaction((tx) async {
      await tx.insert('kv', {'k': 'snapshot', 'v': jsonEncode(snap)}, conflictAlgorithm: ConflictAlgorithm.replace);
      final gen = DateTime.parse(snap['generated_at'] as String).toUtc().toIso8601String();
      await tx.delete('outbox', where: "status = 'applied' and applied_at <= ?", whereArgs: [gen]);
    });
    _reading = null;
  }

  /// عند الخروج: بيانات القراءة تُحذف (تُنزَّل من جديد)، والطابور يبقى (07 §6-4).
  Future<void> clearSnapshot() async {
    await _db.delete('kv', where: 'k = ?', whereArgs: ['snapshot']);
    _reading = null;
  }

  Future<String?> getMeta(String k) async {
    final r = await _db.query('kv', where: 'k = ?', whereArgs: ['meta:$k']);
    return r.isEmpty ? null : r.first['v'] as String;
  }

  Future<void> setMeta(String k, String v) =>
      _db.insert('kv', {'k': 'meta:$k', 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  // ===== الطابور =====
  Future<List<OutboxOp>> ops({List<String>? statuses}) async {
    final rows = await _db.query(
      'outbox',
      where: statuses == null ? null : 'status in (${List.filled(statuses.length, '?').join(',')})',
      whereArgs: statuses,
      orderBy: 'seq',
    );
    return rows.map(OutboxOp.fromRow).toList();
  }

  Future<OutboxOp?> op(String opId) async {
    final rows = await _db.query('outbox', where: 'op_id = ?', whereArgs: [opId]);
    return rows.isEmpty ? null : OutboxOp.fromRow(rows.first);
  }

  Future<String> enqueue(String type, Map<String, dynamic> payload, {String? circleId, String? workDate, String? opId}) async {
    final id = opId ?? _uuid.v4();
    await _db.insert('outbox', {
      'op_id': id,
      'op_type': type,
      'payload': jsonEncode(payload),
      'circle_id': circleId,
      'work_date': workDate,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'status': 'pending',
    });
    return id;
  }

  /// حضور الطلاب: تغييرات متتالية للحلقة واليوم تُدمج في عملية واحدة لم تُرسل بعد (spec/53 §2.1)،
  /// فلا تحتاج إصداراً لا يُعرف دون اتصال. ما أُرسل مرة لا يُمس (قد يكون الخادم طبّقه).
  Future<String> enqueueAttendance(String circleId, String date, List<Map<String, dynamic>> items) async {
    return _db.transaction((tx) async {
      // آخر عملية حضور أو مسح للحلقة واليوم: يُدمج فيها إن كانت حضوراً لم يُرسل؛ وبعد مسح لم يُرسل تُضاف عملية جديدة
      // (الدمج في حضور قبل المسح يقلب الترتيب، فيمسح المسحُ ما اختير بعده)
      final last = await _lastAttendanceOp(tx, circleId, date);
      final rows = [if (last != null && last['op_type'] == OutboxOp.studentAttendance && last['attempts'] == 0) last];
      if (rows.isNotEmpty) {
        final op = OutboxOp.fromRow(rows.first);
        final merged = {
          for (final it in ((op.payload['p_items'] as List?) ?? const []).cast<Map>()) it['student_id'] as String: it.cast<String, dynamic>(),
        };
        for (final it in items) {
          final prev = merged[it['student_id']];
          merged[it['student_id'] as String] = {
            ...it,
            // الإصدار المقروء أول مرة يبقى (هو ما رآه المعلم قبل تعديلاته)
            if (prev != null && prev.containsKey('base_version')) 'base_version': prev['base_version'],
          };
        }
        await tx.update('outbox', {'payload': jsonEncode({...op.payload, 'p_items': merged.values.toList()})},
            where: 'seq = ?', whereArgs: [op.seq]);
        return op.opId;
      }
      final id = _uuid.v4();
      await tx.insert('outbox', {
        'op_id': id,
        'op_type': OutboxOp.studentAttendance,
        'payload': jsonEncode({'p_circle': circleId, 'p_work_date': date, 'p_items': items, 'p_client_op_id': id}),
        'circle_id': circleId,
        'work_date': date,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'status': 'pending',
      });
      return id;
    });
  }

  static Future<Map<String, Object?>?> _lastAttendanceOp(Transaction tx, String circleId, String date) async {
    final rows = await tx.query('outbox',
        where: "op_type in (?, ?) and circle_id = ? and work_date = ? and status = 'pending'",
        whereArgs: [OutboxOp.studentAttendance, OutboxOp.studentAttendanceClear, circleId, date],
        orderBy: 'seq desc',
        limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// مسح حضور طلاب في يوم (ضغطة ثانية على الحالة، طلب المالك 2026-12-08)، دون اتصال كالحضور:
  /// الخطة في planAttendanceClear: يُحذفون من كل حضور لم يُرسل، ويُصفّ `student_attendance.clear` لمن بقي له حضور
  /// في اللقطة ([recorded]) أو في عملية لا تُعدَّل (حضور أُرسل أو طُبّق، أو نشاط للحلقة). يعيد عدد من صُفّ مسحهم للخادم.
  Future<int> clearAttendance(String circleId, String date, List<String> studentIds, {required Set<String> recorded}) {
    return _db.transaction((tx) async {
      final rows = await tx.query('outbox',
          where: "op_type in (?, ?) and circle_id = ? and work_date = ? and status in ('pending', 'needs_attention', 'applied')",
          whereArgs: [OutboxOp.studentAttendance, OutboxOp.circleActivity, circleId, date],
          orderBy: 'seq');
      final plan = planAttendanceClear(rows.map(OutboxOp.fromRow).toList(), studentIds, recorded: recorded);
      for (final e in plan.rewrite.entries) {
        if (e.value == null) {
          await tx.delete('outbox', where: "seq = ? and attempts = 0", whereArgs: [e.key]);
        } else {
          await tx.update('outbox', {'payload': jsonEncode(e.value)}, where: "seq = ? and attempts = 0", whereArgs: [e.key]);
        }
      }
      final toServer = plan.toServer;
      if (toServer.isEmpty) return 0;
      final id = _uuid.v4();
      await tx.insert('outbox', {
        'op_id': id,
        'op_type': OutboxOp.studentAttendanceClear,
        'payload': jsonEncode({'p_circle': circleId, 'p_work_date': date, 'p_students': toServer, 'p_client_op_id': id}),
        'circle_id': circleId,
        'work_date': date,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'status': 'pending',
      });
      return toServer.length;
    });
  }

  /// يحذف عملية لم تُرسل قط (إلغاء عمل ما زال على الجهاز). ما أُرسل لا يُحذف.
  Future<bool> cancelUnsent(String opId) async =>
      await _db.delete('outbox', where: "op_id = ? and status = 'pending' and attempts = 0", whereArgs: [opId]) > 0;

  /// الدفعة التالية بالترتيب (FIFO): تتوقف عند أول عملية تنتظر مهلتها، حفاظاً على الترتيب (07 §2).
  Future<List<OutboxOp>> nextBatch(DateTime now, {int limit = 100}) async {
    final pending = await ops(statuses: ['pending']);
    if (pending.isEmpty) return const [];
    final first = pending.first;
    if (first.nextAttemptAt != null && first.nextAttemptAt!.isAfter(now)) return const [];
    return pending.take(limit).toList();
  }

  Future<void> markSending(List<OutboxOp> batch) => _db.transaction((tx) async {
        for (final o in batch) {
          await tx.rawUpdate('update outbox set attempts = attempts + 1 where seq = ?', [o.seq]);
        }
      });

  /// فشل الشبكة أو الخادم: مهلة متزايدة، وبعد 20 محاولة «تحتاج انتباهاً» (لا حذف).
  Future<void> markRetry(List<OutboxOp> batch, String error, DateTime now) => _db.transaction((tx) async {
        final jitter = (Random().nextDouble() * 0.4) - 0.2;
        for (final o in batch) {
          final attempts = o.attempts + 1;
          await tx.update(
            'outbox',
            {
              'status': attempts >= maxAttempts ? 'needs_attention' : 'pending',
              'next_attempt_at': now.add(backoff(attempts, jitter: jitter)).toUtc().toIso8601String(),
              'last_error': error,
            },
            where: 'seq = ?',
            whereArgs: [o.seq],
          );
        }
      });

  Future<void> markResult(String opId, String status, Map<String, dynamic> result, {DateTime? appliedAt}) async {
    final changed = await _db.update(
      'outbox',
      {
        'status': status,
        'result': jsonEncode(result),
        'applied_at': appliedAt?.toUtc().toIso8601String(),
        'last_error': null,
      },
      where: 'op_id = ?',
      whereArgs: [opId],
    );
    if (changed == 1 && status == 'applied') {
      _recentlyApplied.add(opId);
      if (_recentlyApplied.length > 512) _recentlyApplied.remove(_recentlyApplied.first);
    }
  }

  /// المعلم اطّلع على المرفوض أو التعارض واختار إبقاء ما في الخادم: يُخفى (نسخته في الخادم باقية).
  Future<void> dismiss(String opId) => _db.update('outbox', {'status': 'dismissed'}, where: 'op_id = ?', whereArgs: [opId]);

  /// يحفظ حمولة محلولة (إلغاء عمل عرف معرّف الخادم بعد تطبيق إنشائه).
  Future<void> updatePayload(String opId, Map<String, dynamic> payload) =>
      _db.update('outbox', {'payload': jsonEncode(payload)}, where: 'op_id = ?', whereArgs: [opId]);

  /// يعيد كتابة حمولة عملية لم تُرسل قط (تعديل عمل ما زال على الجهاز). ما أُرسل لا يُمسّ.
  Future<bool> rewriteUnsent(String opId, Map<String, dynamic> payload) async =>
      await _db.update('outbox', {'payload': jsonEncode(payload)}, where: "op_id = ? and status = 'pending' and attempts = 0", whereArgs: [opId]) > 0;

  /// «تحتاج انتباهاً» → إعادة المحاولة الآن.
  Future<void> retryNow(String opId) => _db.update('outbox', {'status': 'pending', 'next_attempt_at': null, 'attempts': 0},
      where: "op_id = ? and status = 'needs_attention'", whereArgs: [opId]);

  Future<({int queued, int review, DateTime? oldest})> counts() async {
    final row = (await _db.rawQuery("""
      select count(case when status in ('pending','needs_attention') then 1 end) as queued,
        count(case when status in ('needs_attention','conflict','invalid','rejected') then 1 end) as review,
        min(case when status in ('pending','needs_attention') then created_at end) as oldest
      from outbox
    """)).single;
    return (queued: row['queued'] as int, review: row['review'] as int,
        oldest: DateTime.tryParse(row['oldest'] as String? ?? ''));
  }
}
