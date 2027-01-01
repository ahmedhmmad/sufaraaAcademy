import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/api.dart';
import '../data/local_views.dart';
import '../data/outbox_op.dart';
import 'device.dart';
import 'errors.dart';
import 'local_store.dart';
import 'profile_gate.dart';
import 'push_channel.dart';
import 'recording_day.dart';

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final apiProvider = Provider<TeacherApi>((ref) => TeacherApi(ref.watch(supabaseProvider)));

final deviceProvider = Provider<DeviceService>((ref) => DeviceService(ref.watch(apiProvider)));

/// الخروج: يُزال رمز Push لهذا الجهاز أولاً، ثم تنتهي الجلسة.
Future<void> signOut(WidgetRef ref) async {
  final db = ref.read(supabaseProvider);
  final uid = db.auth.currentUser?.id;
  await clearPushDevice();
  if (uid != null) await ref.read(deviceProvider).beforeSignOut(uid);
  // بيانات القراءة تُحذف (تُنزَّل من جديد)، والطابور يبقى مقفلاً في قاعدة المستخدم (07 §6)
  try {
    await (await ref.read(storeProvider.future))?.clearSnapshot();
  } catch (_) {}
  await db.auth.signOut();
}

/// تغيّر الجلسة (دخول، خروج، انتهاء): يعيد بناء ما يعتمد عليها.
final authStateProvider = StreamProvider<AuthState>((ref) => ref.watch(supabaseProvider).auth.onAuthStateChange);

/// me(): الملف والصلاحيات للعرض فقط (M9)، والفرض في الخادم.
final meProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  ref.watch(authStateProvider);
  final me = await ref.watch(apiProvider).me();
  // الاسم والجنس للترحيب فور فتح التطبيق في المرة التالية (D185: كان الترحيب ينتظر الشبكة)
  final p = me['profile'] as Map?;
  final uid = p?['id'] as String?;
  if (uid != null) {
    await setProfilePending(uid, teacherProfilePending(me)); // D277: القفل يُرفع ويُوضع من هنا
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('profile:$uid', jsonEncode({'full_name': p?['full_name'], 'gender': p?['gender']}));
    } catch (_) {}
  }
  return me;
});

/// آخر اسم وجنس محفوظين للمستخدم الداخل: يظهر بهما الترحيب قبل وصول me() من الخادم
final cachedProfileProvider = FutureProvider<Map<String, dynamic>?>((ref) async {
  final uid = ref.watch(supabaseProvider).auth.currentUser?.id;
  if (uid == null) return null;
  try {
    final s = (await SharedPreferences.getInstance()).getString('profile:$uid');
    return s == null ? null : (jsonDecode(s) as Map).cast<String, dynamic>();
  } catch (_) {
    return null;
  }
});

/// المستخدم الداخل: لا يتغير بتجديد التوكن، فلا يُعاد فتح القاعدة.
final currentUidProvider = Provider<String?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(supabaseProvider).auth.currentUser?.id;
});

/// قاعدة المستخدم الداخل المشفرة (F2). null قبل الدخول.
final storeProvider = FutureProvider<LocalStore?>((ref) async {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return null;
  final store = await LocalStore.open(uid);
  ref.onDispose(store.close);
  return store;
});

/// يرتفع عند كل تغيير محلي (حفظ، أو مزامنة) فتُعاد قراءة العرض.
class DataVersion extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final dataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);

/// آخر لقطة مع أثر الطابور فوقها (spec/53 §2.1). بلا لقطة بعد: يطلب الاتصال أول مرة.
final localViewsProvider = FutureProvider<LocalViews>((ref) async {
  ref.watch(dataVersionProvider);
  final store = await ref.watch(storeProvider.future);
  if (store == null) throw const NoSnapshot();
  final snap = await store.snapshot();
  if (snap == null) throw const NoSnapshot();
  return LocalViews(snap, await store.ops());
});

/// الساعة (تُستبدل في الاختبارات)
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final daySessionProvider = Provider<DaySession>((ref) => DaySession());

/// يوم الرصد: يثبت على اليوم الذي بدأت فيه الجلسة حتى 4:00 فجراً، وإن فُتح التطبيق ليلاً فأمس ما دام رصده لم يكتمل.
class RecordingDay extends Notifier<String> {
  @override
  String build() {
    final now = ref.watch(clockProvider)();
    final views = ref.watch(localViewsProvider).value;
    final session = ref.watch(daySessionProvider);
    final current = recordingDay(now);
    if (session.shown != null && (session.current == current || session.unsaved)) return session.shown!;
    if (views == null) return ymd(now); // لا لقطة بعد: لا يُثبَّت يوم
    session.current = current;
    return session.shown = views.unfinished(current) > 0 ? current : ymd(now);
  }

  /// اختيار المعلم؛ يسقط ببداية يوم رصد جديد
  void choose(DateTime date) {
    final session = ref.read(daySessionProvider);
    session.current = recordingDay(ref.read(clockProvider)());
    state = session.shown = ymd(date);
  }

  /// عند عودة التطبيق وكل دقيقة: هل بدأ يوم رصد جديد؟
  void check() {
    final session = ref.read(daySessionProvider);
    if (session.shown == null || session.current == recordingDay(ref.read(clockProvider)()) || session.unsaved) return;
    ref.invalidateSelf();
  }
}

final recordingDayProvider = NotifierProvider<RecordingDay, String>(RecordingDay.new);

/// اليوم المعروض بصيغة الخادم.
final selectedYmdProvider = Provider<String>((ref) => ref.watch(recordingDayProvider));

final teacherDayProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final views = await ref.watch(localViewsProvider.future);
  final day = views.teacherDay(ref.watch(selectedYmdProvider), ref.watch(clockProvider)());
  final circles = day['circles'] as List?;
  if (circles != null && circles.isNotEmpty && day['work_enabled'] == true) {
    final id = circles.first['id'] as String;
    ref.read(circleDayProvider(id).future).ignore();
  }
  return day;
});

final circleDayProvider = FutureProvider.family<Map<String, dynamic>, String>((ref, circleId) async {
  final views = await ref.watch(localViewsProvider.future);
  return views.circleDay(circleId, ref.watch(selectedYmdProvider), ref.watch(clockProvider)());
});

final examsToScoreProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final views = await ref.watch(localViewsProvider.future);
  return views.examsToScore();
});

final examSheetProvider = FutureProvider.family<Map<String, dynamic>, String>((ref, id) async {
  final views = await ref.watch(localViewsProvider.future);
  final sheet = views.examSheet(id);
  if (sheet == null) throw ApiError('invalid_state', reason: 'exam_not_scoring');
  return sheet;
});

final notificationsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  if (ref.watch(currentUidProvider) == null) return [];
  return (await ref.watch(apiProvider).notifications()).cast<Map<String, dynamic>>();
});

final unreadNotificationsProvider = FutureProvider<int>((ref) async {
  if (ref.watch(currentUidProvider) == null) return 0;
  return ref.watch(apiProvider).unreadNotifications();
});

void refreshNotifications(WidgetRef ref) {
  ref.invalidate(notificationsProvider);
  ref.invalidate(unreadNotificationsProvider);
}

final unreadMessagesProvider = FutureProvider<int>((ref) async {
  try {
    return await ref.watch(apiProvider).unreadMessages();
  } catch (_) {
    return 0;
  }
});

/// رئيسية المعلم والطلاب بتصميم Figma الثاني (D158): من الخادم بالاتصال. بلا اتصال: آخر ما وصل في هذه الجلسة،
/// أو null فتعرض الشاشة ما في اللقطة وحده (اليوم والإقرار والحلقات).
Map<String, dynamic>? _lastHome;
final appHomeProvider = FutureProvider<Map<String, dynamic>?>((ref) async {
  ref.watch(dataVersionProvider);
  try {
    return _lastHome = await ref.watch(apiProvider).teacherAppHome();
  } on ApiError catch (e) {
    if (e.code == 'network') return _lastHome;
    rethrow;
  }
});

List<Map<String, dynamic>>? _lastStudents;
final appStudentsProvider = FutureProvider<List<Map<String, dynamic>>?>((ref) async {
  ref.watch(dataVersionProvider);
  try {
    return _lastStudents = (await ref.watch(apiProvider).teacherAppStudents()).cast<Map<String, dynamic>>();
  } on ApiError catch (e) {
    if (e.code == 'network') return _lastStudents;
    rethrow;
  }
});
