// هل يحتوي ملف الخط (TTF/OTF) على الحروف العربية؟ (طلب المالك 2026-11-18: رُفع «Times New Roman Cyr» بلا عربية فطُبع الكتاب
// بالخط البديل). يقرأ جدول cmap مباشرة (الصيغتان 4 و12) ويبحث عن الألف U+0627 والباء U+0628. WOFF/WOFF2 مضغوطان: لا يُفحصان.
export function fontHasArabic(buf: Buffer): boolean | null {
  if (buf.length < 12) return false;
  const tag = buf.toString('latin1', 0, 4);
  if (tag === 'wOFF' || tag === 'wOF2') return null;
  const numTables = buf.readUInt16BE(4);
  let cmap = -1;
  for (let i = 0; i < numTables; i++) {
    const rec = 12 + i * 16;
    if (rec + 16 > buf.length) return false;
    if (buf.toString('latin1', rec, rec + 4) === 'cmap') cmap = buf.readUInt32BE(rec + 8);
  }
  if (cmap < 0 || cmap + 4 > buf.length) return false;
  const n = buf.readUInt16BE(cmap + 2);
  const has = (cp: number) => {
    for (let i = 0; i < n; i++) {
      const sub = cmap + buf.readUInt32BE(cmap + 4 + i * 8 + 4);
      if (sub + 4 > buf.length) continue;
      const fmt = buf.readUInt16BE(sub);
      if (fmt === 4) {
        const segX2 = buf.readUInt16BE(sub + 6);
        const ends = sub + 14;
        const starts = ends + segX2 + 2;
        for (let s = 0; s < segX2 / 2; s++) {
          const end = buf.readUInt16BE(ends + s * 2);
          const start = buf.readUInt16BE(starts + s * 2);
          if (cp >= start && cp <= end && end !== 0xffff) return true;
        }
      } else if (fmt === 12) {
        const groups = buf.readUInt32BE(sub + 12);
        for (let g = 0; g < groups; g++) {
          const o = sub + 16 + g * 12;
          if (cp >= buf.readUInt32BE(o) && cp <= buf.readUInt32BE(o + 4)) return true;
        }
      }
    }
    return false;
  };
  return has(0x0627) && has(0x0628);
}
