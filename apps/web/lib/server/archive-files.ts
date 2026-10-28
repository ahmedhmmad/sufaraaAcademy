// تخزين ملفات الأرشيف (المحاضر والتعاميم والخطط) على قرص الخادم: المسار من ARCHIVE_DIR، والمفتاح عشوائي لا يدل على الاسم.
// قاعدة البيانات تحمل البيانات الوصفية وصلاحيات القراءة (RLS)؛ والملف لا يُقدَّم إلا عبر مسار يتحقق من الصلاحية.
import { randomUUID } from 'node:crypto';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';

export const MAX_ARCHIVE_BYTES = 15 * 1024 * 1024;

/** الامتداد المسموح ← نوع المحتوى */
export const ALLOWED_TYPES: Record<string, string> = {
  pdf: 'application/pdf',
  doc: 'application/msword',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  xls: 'application/vnd.ms-excel',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  webp: 'image/webp',
};

/** ما يُعرض داخل المتصفح مباشرة (الباقي يُنزَّل) */
export const INLINE_TYPES = new Set(['application/pdf', 'image/png', 'image/jpeg', 'image/webp']);

export function archiveDir(): string {
  return process.env.ARCHIVE_DIR || path.join(process.cwd(), '.data', 'archive');
}

export function extensionOf(name: string): string {
  return (name.split('.').pop() ?? '').toLowerCase();
}

export async function saveArchiveFile(bytes: Buffer, ext: string): Promise<string> {
  const key = `${randomUUID()}.${ext}`;
  await mkdir(archiveDir(), { recursive: true });
  await writeFile(path.join(archiveDir(), key), bytes, { mode: 0o640 });
  return key;
}

export async function readArchiveFile(key: string): Promise<Buffer> {
  if (!/^[0-9a-f-]{36}\.[a-z0-9]{2,5}$/.test(key)) throw new Error('bad_key');
  return readFile(path.join(archiveDir(), key));
}

export async function removeArchiveFile(key: string): Promise<void> {
  if (!/^[0-9a-f-]{36}\.[a-z0-9]{2,5}$/.test(key)) return;
  await rm(path.join(archiveDir(), key), { force: true });
}
