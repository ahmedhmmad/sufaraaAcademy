// D277: فحص ملف السيرة الذاتية (المتصفح والخادم): الامتداد والحجم وبصمة بداية الملف، برسالة تذكر السبب والحل.
export const MAX_CV_BYTES = 5 * 1024 * 1024;
export const CV_ACCEPT = '.pdf,.doc,.docx,.png,.jpg,.jpeg,.webp';
const EXTENSIONS = ['pdf', 'doc', 'docx', 'png', 'jpg', 'jpeg', 'webp'];

export const cvExtension = (name: string) => (name.includes('.') ? name.split('.').pop()! : '').toLowerCase();

export function cvProblem(name: string, size: number): string | null {
  if (!EXTENSIONS.includes(cvExtension(name))) return 'نوع الملف غير مقبول. ارفع السيرة الذاتية بصيغة PDF أو Word أو صورة (JPG أو PNG)';
  if (size === 0) return 'الملف فارغ. افتحه على جهازك وتأكد من محتواه ثم ارفعه';
  if (size > MAX_CV_BYTES) return `حجم الملف ${(size / 1024 / 1024).toFixed(1)} ميجابايت، والحد 5 ميجابايت. صغّره أو احفظه بصيغة PDF ثم ارفعه`;
  return null;
}

/** المحتوى يطابق الامتداد (لا يُقبل ملف آخر غُيّر اسمه) */
export function cvContentMatches(b: Uint8Array, ext: string): boolean {
  const at = (i: number, ...xs: number[]) => xs.every((x, k) => b[i + k] === x);
  if (ext === 'pdf') return at(0, 0x25, 0x50, 0x44, 0x46);
  if (ext === 'docx') return at(0, 0x50, 0x4b, 0x03, 0x04);
  if (ext === 'doc') return at(0, 0xd0, 0xcf, 0x11, 0xe0);
  if (ext === 'png') return at(0, 0x89, 0x50, 0x4e, 0x47);
  if (ext === 'jpg' || ext === 'jpeg') return at(0, 0xff, 0xd8, 0xff);
  if (ext === 'webp') return at(0, 0x52, 0x49, 0x46, 0x46) && at(8, 0x57, 0x45, 0x42, 0x50);
  return false;
}
