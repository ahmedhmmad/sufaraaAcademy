// نقطة الاستيراد في الخادم (spec/85): نوع الملف من محتواه لا من امتداده، ومهلة للتحويل.
import { importDocx } from './docx';
import { importPdf } from './pdf';
import { IMPORT_LIMITS, ImportError, type ImportKind, type ImportResult } from './types';
import { importCsv, importXlsx } from './xlsx';
import { openZip } from './zip';

export { ImportError } from './types';

export async function detectKind(buf: Buffer, name: string): Promise<ImportKind> {
  if (buf.subarray(0, 1024).includes('%PDF-')) return 'pdf';
  if (buf[0] === 0x50 && buf[1] === 0x4b && buf[2] === 0x03 && buf[3] === 0x04) {
    const zip = await openZip(buf);
    if (zip.file('word/document.xml')) return 'docx';
    if (zip.file('xl/workbook.xml')) return 'xlsx';
    throw new ImportError('الملفات المدعومة: Word (.docx) وExcel (.xlsx) وCSV وPDF');
  }
  if (buf[0] === 0xd0 && buf[1] === 0xcf && buf[2] === 0x11 && buf[3] === 0xe0) {
    throw new ImportError('ملف Word أو Excel بصيغة قديمة (.doc أو .xls): افتحه واحفظه بصيغة .docx أو .xlsx ثم استورده');
  }
  if (/\.(csv|txt)$/i.test(name) && !buf.subarray(0, 4096).includes(0)) return 'csv';
  throw new ImportError('الملفات المدعومة: Word (.docx) وExcel (.xlsx) وCSV وPDF');
}

export async function importFile(buf: Buffer, name: string): Promise<ImportResult> {
  if (buf.length > IMPORT_LIMITS.bytes) throw new ImportError('الملف أكبر من 10 ميجابايت');
  const kind = await detectKind(buf, name);
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new ImportError('استغرق تحويل الملف وقتاً طويلاً: جرّب ملفاً أصغر')), IMPORT_LIMITS.ms);
  });
  const work = kind === 'docx' ? importDocx(buf) : kind === 'xlsx' ? importXlsx(buf) : kind === 'pdf' ? importPdf(buf) : Promise.resolve(importCsv(buf));
  try {
    return await Promise.race([work, timeout]);
  } finally {
    clearTimeout(timer);
  }
}
