import JSZip from 'jszip';
import { IMPORT_LIMITS, ImportError } from './types';

/** حجم الملف بعد فك الضغط من الفهرس المركزي (قبل فكه) */
export function unzippedSize(f: JSZip.JSZipObject): number {
  return (f as unknown as { _data?: { uncompressedSize?: number } })._data?.uncompressedSize ?? 0;
}

/** يفتح ملف zip (docx/xlsx) ويرفض ما يتجاوز مجموعه بعد فك الضغط الحد (zip bomb) */
export async function openZip(buf: Buffer): Promise<JSZip> {
  let zip: JSZip;
  try {
    zip = await JSZip.loadAsync(buf);
  } catch {
    throw new ImportError('تعذّرت قراءة الملف: ليس ملف Office سليماً');
  }
  let total = 0;
  zip.forEach((_, f) => {
    total += unzippedSize(f);
  });
  if (total > IMPORT_LIMITS.unzipped) throw new ImportError('الملف كبير جداً بعد فك ضغطه');
  return zip;
}

export async function zipText(zip: JSZip, name: string): Promise<string | null> {
  const f = zip.file(name);
  return f ? f.async('string') : null;
}
