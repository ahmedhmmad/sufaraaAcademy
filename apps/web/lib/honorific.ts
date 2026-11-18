// «اللقب» قبل الاسم في الرسميات (spec/45، D127): «د. أحمد محمد». الاسم نفسه لا يتغيّر.
export const withHonorific = (name: string, honorific?: string | null) => (honorific?.trim() ? `${honorific.trim()} ${name}` : name);

// الأجزاء المركّبة تُعدّ جزءاً واحداً: «عبد الله»، «أبو زعنونة»، «نور الدين»، «جاد الله»
const JOIN_NEXT = new Set(['عبد', 'أبو', 'ابو', 'أبي', 'ابي', 'ابن', 'بن', 'بنت', 'آل', 'ال']);
const JOIN_PREV = new Set(['الدين', 'الله']);

/** أجزاء الاسم مع ضمّ المركّب منها */
export function nameParts(full: string): string[] {
  const words = full.trim().split(/\s+/).filter(Boolean);
  const parts: string[] = [];
  for (let i = 0; i < words.length; i++) {
    let w = words[i]!;
    while (JOIN_NEXT.has(w.split(' ').pop()!) && i + 1 < words.length) w = `${w} ${words[++i]}`;
    if (JOIN_PREV.has(w) && parts.length) parts[parts.length - 1] = `${parts[parts.length - 1]} ${w}`;
    else parts.push(w);
  }
  return parts;
}

/** الاسم الثلاثي للتوقيع (بطلب المالك 2026-11-19): الاسم والأب والعائلة */
export function threePartName(full: string): string {
  const p = nameParts(full);
  return p.length <= 3 ? p.join(' ') : [p[0], p[1], p[p.length - 1]].join(' ');
}

/** سطر الاسم تحت التوقيع: «د. أحمد محمد أبو زعنونة» */
export const signerDisplay = (name: string, honorific?: string | null) => withHonorific(threePartName(name), honorific);

/** الاسم المختصر للبطاقات الضيقة (الشريط الجانبي، بطلب المالك): الاسم الأول والأخير */
export function shortName(full: string): string {
  const p = nameParts(full);
  return p.length <= 2 ? p.join(' ') : `${p[0]} ${p[p.length - 1]}`;
}
