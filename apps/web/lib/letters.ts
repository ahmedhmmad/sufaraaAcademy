// نص الكتاب الرسمي (D124): يُكتب سطراً لكل فقرة، ويُحوَّل إلى كتل يرسمها الـPDF:
// سطر يبدأ بـ «أولًا:» … «عاشرًا:» أو بـ «## » ← عنوان قسم؛ وسطر يبدأ بـ «- » أو «• » أو «1. » أو «١- » ← بند مرقّم؛ وغيره فقرة.
export interface LetterBlock { t: 'h' | 'p' | 'li'; x: string }

const ORDINALS = /^(أولاً|أولًا|اولا|ثانياً|ثانيًا|ثالثاً|ثالثًا|رابعاً|رابعًا|خامساً|خامسًا|سادساً|سادسًا|سابعاً|سابعًا|ثامناً|ثامنًا|تاسعاً|تاسعًا|عاشراً|عاشرًا)\s*[:：]/;

export function parseLetterBody(text: string): LetterBlock[] {
  return text
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean)
    .map((l): LetterBlock => {
      if (l.startsWith('## ')) return { t: 'h', x: l.slice(3).trim() };
      if (ORDINALS.test(l)) return { t: 'h', x: l };
      const li = /^(?:[-•*]|[0-9٠-٩]+\s*[-.)])\s+(.*)$/.exec(l);
      if (li) return { t: 'li', x: li[1]!.trim() };
      return { t: 'p', x: l };
    });
}

export function letterBodyText(blocks: LetterBlock[]): string {
  return blocks.map((b) => (b.t === 'li' ? `- ${b.x}` : b.t === 'h' && !ORDINALS.test(b.x) ? `## ${b.x}` : b.x)).join('\n');
}

export const LETTER_DEFAULTS = {
  title: 'تعميم إداري',
  greeting: 'السلام عليكم ورحمة الله وبركاته، وبعد:',
  closing: 'شاكرين لكم حسن تعاونكم.\nوالله ولي التوفيق.',
  issuer_line: 'إدارة أكاديمية سفراء القرآن',
};
