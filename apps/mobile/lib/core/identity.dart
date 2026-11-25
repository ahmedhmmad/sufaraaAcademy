// معرّفات الدخول: نقل حرفي لقاعدة apps/web/lib/identity.ts (spec/11، والفجوة 50 §4-ط).
// test/identity_test.dart يحمل نفس حالات الويب؛ أي تغيير هنا يتبعه تغيير هناك.

final usernameRe = RegExp(r'^[a-z0-9._]{4,30}$');
final e164Re = RegExp(r'^\+[1-9][0-9]{6,14}$');

/// البادئة المحجوزة للبريد الاصطناعي المشتق من الجوال.
const phoneLoginPrefix = 'tel.';

/// الأرقام العربية والفارسية (٠١٢ ۰۱۲) إلى لاتينية: من يكتب رقم هويته بلوحة عربية (D170).
String latinDigits(String input) => input.replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) => String.fromCharCode(0x30 + (m[0]!.codeUnitAt(0) & 0xf)));

String normalizeUsername(String input) => latinDigits(input).trim().toLowerCase();

bool isValidUsername(String username) => usernameRe.hasMatch(username) && !username.startsWith(phoneLoginPrefix);

/// البريد الاصطناعي لاسم المستخدم (بلا MX، ولا يُرسل إليه شيء: D31).
String usernameToLoginEmail(String username, String academyDomain) =>
    '${normalizeUsername(username)}@users.$academyDomain';

/// ولي الأمر يدخل بجوّاله، ويُخزَّن في Auth ببريد اصطناعي مشتق منه.
String phoneToLoginEmail(String phone, String academyDomain) =>
    '$phoneLoginPrefix${phone.replaceAll(RegExp(r'\D'), '')}@users.$academyDomain';

/// بريد حقيقي، أو جوال E.164، أو اسم مستخدم: كلها تنتهي ببريد دخول، وإلا null.
String? resolveLoginEmail(String input, String academyDomain) {
  final value = latinDigits(input).trim();
  if (value.isEmpty) return null;
  if (value.contains('@')) return value.toLowerCase();
  if (e164Re.hasMatch(value)) return phoneToLoginEmail(value, academyDomain);
  final username = normalizeUsername(value);
  if (isValidUsername(username)) return usernameToLoginEmail(username, academyDomain);
  return null;
}

/// علم تغيير كلمة المرور الإلزامي من ردّ me(): داخل `profile` كما يقرؤه الويب (lib/gate.ts)، لا في الجذر (D169)
bool mustChangePassword(Map<String, dynamic> me) => (me['profile'] as Map?)?['must_change_password'] == true;

/// اسم المستخدم من رقم الهوية (D170)، كـ nationalIdToUsername في الويب؛ null إن لم يصلح اسماً.
String? nationalIdToUsername(String input) {
  final v = latinDigits(input).replaceAll(RegExp('[\\s\\-_.\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '').toLowerCase();
  return v.isNotEmpty && isValidUsername(v) ? v : null;
}
