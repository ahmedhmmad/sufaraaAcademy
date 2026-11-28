// نص الكتاب الرسمي (D124، D143): نقلٌ حرفي لـ apps/web/lib/letters.ts (parseLetterBody وletterBodyText)،
// واختبار test/letters_test.dart يعيد أمثلة اختبار الويب. سطر لكل فقرة: «أولًا:» أو «## » عنوان، و«- » أو «1. » بند مرقّم،
// و«• » نقطي، و«>> » في الوسط، و«[صورة 2]» صورة، وأسطر فيها «|» جدول؛ و**عريض** و__تسطير__ داخل السطر.

/// كتلة: النوع t (h، p، li، ul، tbl، img)، والنص x، والتوسيط، وصفوف الجدول، ورقم الصورة
typedef LetterBlock = Map<String, dynamic>;

final _ordinals = RegExp(r'^(أولاً|أولًا|اولا|ثانياً|ثانيًا|ثالثاً|ثالثًا|رابعاً|رابعًا|خامساً|خامسًا|سادساً|سادسًا|سابعاً|سابعًا|ثامناً|ثامنًا|تاسعاً|تاسعًا|عاشراً|عاشرًا)\s*[:：]');
final _img = RegExp(r'^\[\s*صورة\s*([0-9٠-٩]+)\s*\]$');
const _arDigits = '٠١٢٣٤٥٦٧٨٩';
String _toLatin(String s) => s.split('').map((c) => _arDigits.contains(c) ? '${_arDigits.indexOf(c)}' : c).join();
bool _isRow(String l) => l.contains('|') && l.replaceAll(RegExp(r'[|\s]'), '').isNotEmpty;
List<String> _cells(String l) {
  final parts = l.split('|').map((c) => c.trim()).toList();
  if (l.trim().startsWith('|')) parts.removeAt(0);
  if (l.trim().endsWith('|') && parts.isNotEmpty) parts.removeLast();
  return parts.take(10).toList();
}

List<LetterBlock> parseLetterBody(String text) {
  final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).toList();
  final out = <LetterBlock>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty) continue;
    if (_isRow(l)) {
      final rows = <List<String>>[];
      while (i < lines.length && lines[i].isNotEmpty && _isRow(lines[i])) {
        // سطر الفاصل في جداول ماركداون (---|---) يُتجاهَل
        if (!RegExp(r'^[|\s:-]+$').hasMatch(lines[i])) rows.add(_cells(lines[i]));
        i++;
      }
      i--;
      if (rows.isNotEmpty) out.add({'t': 'tbl', 'rows': rows.take(50).toList()});
      continue;
    }
    final img = _img.firstMatch(l);
    if (img != null) {
      out.add({'t': 'img', 'n': int.parse(_toLatin(img.group(1)!))});
      continue;
    }
    if (l.startsWith('>> ')) {
      out.add({'t': 'p', 'x': l.substring(3).trim(), 'align': 'center'});
      continue;
    }
    if (l.startsWith('## ')) {
      out.add({'t': 'h', 'x': l.substring(3).trim()});
      continue;
    }
    if (_ordinals.hasMatch(l)) {
      out.add({'t': 'h', 'x': l});
      continue;
    }
    if (l.startsWith('• ')) {
      out.add({'t': 'ul', 'x': l.substring(2).trim()});
      continue;
    }
    final li = RegExp(r'^(?:[-*]|[0-9٠-٩]+\s*[-.)])\s+(.*)$').firstMatch(l);
    if (li != null) {
      out.add({'t': 'li', 'x': li.group(1)!.trim()});
      continue;
    }
    out.add({'t': 'p', 'x': l});
  }
  return out;
}

String letterBodyText(List<LetterBlock> blocks) => blocks.map((b) {
      final t = b['t'];
      if (t == 'tbl') return (b['rows'] as List).map((r) => '| ${(r as List).join(' | ')} |').join('\n');
      if (t == 'img') return '[صورة ${b['n']}]';
      if (t == 'li') return '- ${b['x']}';
      if (t == 'ul') return '• ${b['x']}';
      if (t == 'h') return _ordinals.hasMatch('${b['x']}') ? '${b['x']}' : '## ${b['x']}';
      if (t == 'hr' || t == 'pb') return '';
      return b['align'] == 'center' ? '>> ${b['x']}' : '${b['x']}';
    }).join('\n');

/// التنسيق المتقدم (D202): حجم الخط واللون والمحاذاة والإزاحة ودمج الخلايا… لا يحفظه المحرّر النصي في التطبيق،
/// فالكتاب الذي فيه يُعرض هنا ونصه يُعدَّل من الموقع (وإلا ضاع تنسيقه عند الحفظ).
bool hasRichFormatting(List<LetterBlock> blocks) => blocks.any((b) =>
    const ['r', 'ind', 'lh', 'lv', 'm', 'hd', 'cs'].any(b.containsKey) ||
    (b['align'] != null && b['align'] != 'center') ||
    b['t'] == 'hr' ||
    b['t'] == 'pb');

/// القيم الافتراضية للكتاب الجديد (letters.ts LETTER_DEFAULTS)
const letterDefaults = (
  title: 'تعميم إداري',
  greeting: 'السلام عليكم ورحمة الله وبركاته، وبعد:',
  closing: 'شاكرين لكم حسن تعاونكم.\nوالله ولي التوفيق.',
  issuerLine: 'إدارة أكاديمية سفراء القرآن',
);
