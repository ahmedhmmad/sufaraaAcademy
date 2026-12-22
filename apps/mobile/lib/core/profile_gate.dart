import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// قفل «حدّث بياناتك» (D277، spec/114 §4): حساب المعلم الذي قال الخادم إن بياناته لم تُؤكَّد (me().teacher_profile_pending)،
/// أو null. يُحفظ على الجهاز كي لا يُفتح التطبيق بقطع الاتصال بعد القفل، ويُربط بالحساب كي لا يُقفل على غيره.
/// يقفل الشاشات وحدها: ما في الطابور يُرسل كالمعتاد.
final profilePendingFor = ValueNotifier<String?>(null);

const _key = 'profile_pending_uid';

bool teacherProfilePending(Map<String, dynamic> me) => me['teacher_profile_pending'] == true;

Future<void> loadProfileGate() async {
  try {
    profilePendingFor.value = (await SharedPreferences.getInstance()).getString(_key);
  } catch (_) {}
}

/// بعد كل قراءة لـme() وبعد الحفظ
Future<void> setProfilePending(String uid, bool pending) async {
  if (!pending && profilePendingFor.value != uid) return;
  profilePendingFor.value = pending ? uid : null;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (pending) {
      await prefs.setString(_key, uid);
    } else {
      await prefs.remove(_key);
    }
  } catch (_) {}
}

/// وجهة التوجيه لصاحب جلسة مكتملة: شاشة الإكمال ما دام مقفلاً (والمزامنة متاحة له)، والرئيسية متى فُتح. null = ابقَ.
String? profileGateRedirect({required String? uid, required String? pendingFor, required String location}) {
  final locked = uid != null && pendingFor == uid;
  if (locked) return location == '/complete-profile' || location == '/sync' ? null : '/complete-profile';
  return location == '/complete-profile' ? '/home' : null;
}
