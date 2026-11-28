// قارئ XML صغير لملفات Office (spec/85): شجرة عناصر بأسمائها وسماتها ونصوصها. لا DTD ولا كيانات خارجية
// (تُتجاهل <!DOCTYPE> كلها فلا XXE)، والكيانات الخمسة والرقمية فقط تُفك.

export interface XNode {
  n: string;
  a: Record<string, string>;
  c: XNode[];
  /** نص العقدة النصية (n = '#text') */
  t?: string;
}

const ENT: Record<string, string> = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
export function decodeEntities(s: string): string {
  return s.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-z]+);/g, (m, e: string) => {
    if (e[0] === '#') {
      const cp = e[1] === 'x' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      return Number.isFinite(cp) && cp > 0 && cp <= 0x10ffff ? String.fromCodePoint(cp) : '';
    }
    return ENT[e] ?? m;
  });
}

const TOKEN = /<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|<\?[\s\S]*?\?>|<!DOCTYPE[^[>]*(?:\[[\s\S]*?\])?\s*>|<![^>]*>|<(\/?)([^\s/>]+)((?:\s+[^\s=/>]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*(\/?)>|([^<]+)/g;
const ATTR = /([^\s=]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;

export function parseXml(src: string): XNode {
  const root: XNode = { n: '#root', a: {}, c: [] };
  const stack: XNode[] = [root];
  let m: RegExpExecArray | null;
  TOKEN.lastIndex = 0;
  while ((m = TOKEN.exec(src))) {
    const top = stack[stack.length - 1]!;
    if (m[1] !== undefined) top.c.push({ n: '#text', a: {}, c: [], t: m[1] });
    else if (m[6] !== undefined) top.c.push({ n: '#text', a: {}, c: [], t: decodeEntities(m[6]) });
    else if (m[3] !== undefined) {
      if (m[2] === '/') {
        // إغلاق: يرجع إلى أقرب عنصر بالاسم نفسه (يتحمل ملفاً غير سليم دون أن ينهار)
        for (let i = stack.length - 1; i > 0; i--) {
          if (stack[i]!.n === m[3]) {
            stack.length = i;
            break;
          }
        }
        continue;
      }
      const a: Record<string, string> = {};
      let am: RegExpExecArray | null;
      ATTR.lastIndex = 0;
      while ((am = ATTR.exec(m[4] ?? ''))) a[am[1]!] = decodeEntities(am[2] ?? am[3] ?? '');
      const node: XNode = { n: m[3], a, c: [] };
      top.c.push(node);
      if (m[5] !== '/') stack.push(node);
    }
  }
  return root;
}

export const kids = (x: XNode | undefined, name: string): XNode[] => (x ? x.c.filter((c) => c.n === name) : []);
export const kid = (x: XNode | undefined, name: string): XNode | undefined => x?.c.find((c) => c.n === name);

/** أول عنصر بالاسم في الشجرة (بحث بالعمق) */
export function findDeep(x: XNode, name: string): XNode | undefined {
  for (const c of x.c) {
    if (c.n === name) return c;
    const f = findDeep(c, name);
    if (f) return f;
  }
  return undefined;
}

/** كل العناصر بالاسم في الشجرة */
export function findAll(x: XNode, name: string, out: XNode[] = []): XNode[] {
  for (const c of x.c) {
    if (c.n === name) out.push(c);
    findAll(c, name, out);
  }
  return out;
}
