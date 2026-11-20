import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/api.dart';
import 'device.dart';

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final apiProvider = Provider<TeacherApi>((ref) => TeacherApi(ref.watch(supabaseProvider)));

final deviceProvider = Provider<DeviceService>((ref) => DeviceService(ref.watch(apiProvider)));

/// الخروج: يُزال رمز Push لهذا الجهاز أولاً، ثم تنتهي الجلسة.
Future<void> signOut(WidgetRef ref) async {
  final db = ref.read(supabaseProvider);
  final uid = db.auth.currentUser?.id;
  if (uid != null) await ref.read(deviceProvider).beforeSignOut(uid);
  await db.auth.signOut();
}

/// تغيّر الجلسة (دخول، خروج، انتهاء): يعيد بناء ما يعتمد عليها.
final authStateProvider = StreamProvider<AuthState>((ref) => ref.watch(supabaseProvider).auth.onAuthStateChange);

/// me(): الملف والصلاحيات للعرض فقط (M9)، والفرض في الخادم.
final meProvider = FutureProvider<Map<String, dynamic>>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(apiProvider).me();
});

/// يوم المعلم للتاريخ المختار (null = اليوم بتوقيت المركز، يحدده الخادم).
class SelectedDate extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;
  void set(DateTime? d) => state = d;
}

final selectedDateProvider = NotifierProvider<SelectedDate, DateTime?>(SelectedDate.new);

final teacherDayProvider = FutureProvider<Map<String, dynamic>>((ref) {
  final date = ref.watch(selectedDateProvider);
  return ref.watch(apiProvider).teacherDay(date);
});

final circleDayProvider = FutureProvider.family<Map<String, dynamic>, String>((ref, circleId) {
  final date = ref.watch(selectedDateProvider);
  return ref.watch(apiProvider).circleDay(circleId, date);
});

final unreadNotificationsProvider = FutureProvider<int>((ref) async {
  try {
    return await ref.watch(apiProvider).unreadNotifications();
  } catch (_) {
    return 0;
  }
});

final unreadMessagesProvider = FutureProvider<int>((ref) async {
  try {
    return await ref.watch(apiProvider).unreadMessages();
  } catch (_) {
    return 0;
  }
});
