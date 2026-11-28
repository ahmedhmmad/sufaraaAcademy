// استيراد محتوى ملف Word أو Excel أو PDF إلى نص الكتاب (spec/85): الخادم يحوّل الملف إلى كتل كتل النص نفسها (D143)
// دون حفظ الملف، والصور تعود للمتصفح فيرفعها لمسودة الكتاب بمسار الصور القائم. لا HTML من الملف: كل نص يُنظَّف هنا ويُهرَّب عند الرسم.

export type ImportKind = 'docx' | 'xlsx' | 'csv' | 'pdf';

export type ImportBlock =
  | { t: 'h' | 'p' | 'li' | 'ul'; x: string; align?: 'center' }
  /** جدول: أول صف رأسه، والعنوان اسم الورقة في Excel (heading: يُطبع عنواناً قبله) */
  | { t: 'tbl'; rows: string[][]; title?: string; heading?: boolean }
  /** صورة برقمها المحلي في الاستيراد؛ تُستبدل برقمها في الكتاب بعد رفعها */
  | { t: 'img'; k: number };

export type ImportMime = 'image/png' | 'image/jpeg' | 'image/webp';
export interface ImportImage {
  k: number;
  ext: 'png' | 'jpg' | 'webp';
  mime: ImportMime;
  /** base64 */
  data: string;
}

export interface ImportResult {
  kind: ImportKind;
  blocks: ImportBlock[];
  images: ImportImage[];
  warnings: string[];
}

/** خطأ يُعرض للمستخدم كما هو */
export class ImportError extends Error {}

/** حدود القراءة (لا تمنع الكتاب: ما زاد يُبلَّغ به) */
export const IMPORT_LIMITS = {
  /** حجم الملف (يطابق حد البوابة client_max_body_size 10m) */
  bytes: 10 * 1024 * 1024,
  /** مجموع الملفات بعد فك الضغط (منع zip bomb) */
  unzipped: 100 * 1024 * 1024,
  image: 8 * 1024 * 1024,
  images: 20,
  pdfPages: 50,
  sheetRows: 1000,
  sheetCols: 60,
  ms: 20_000,
} as const;

/** تنظيف نص قادم من الملف: بلا محارف تحكم ولا علامات اتجاه خفية (تأتي مع أرقام الهوية المنسوخة)، و«|» لا يصير جدولاً، والشرطات السفلية والنجوم المكررة (فراغات النماذج) لا تصير تنسيقاً */
export function cleanText(s: string, nfkc = false): string {
  return (nfkc ? s.normalize('NFKC') : s.normalize('NFC'))
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F­​-‏‪-‮⁦-⁩﻿]/g, '')
    .replace(/\|/g, '｜')
    .replace(/_{2,}/g, '……')
    .replace(/\*{2,}/g, '*')
    .replace(/\s+/g, ' ');
}
