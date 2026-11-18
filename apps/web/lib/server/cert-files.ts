// ملفات الشهادات على قرص الخادم (D91): ملفات PDF الصادرة (CERT_DIR)، وصور التوقيعات (SIGNATURE_DIR) في مجلد منفصل
// لا يقدّمه أي مسار قراءة (AC-8.6)؛ يقرؤها مولّد الشهادة وحده. المفاتيح عشوائية لا تدل على أصحابها.
import { randomUUID } from 'node:crypto';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';

const KEY_RE = /^[0-9a-f-]{36}\.(png|webp|jpg|jpeg|pdf|ttf|otf|woff|woff2)$/;
const dir = (kind: 'pdf' | 'sig') =>
  kind === 'pdf' ? process.env.CERT_DIR || path.join(process.cwd(), '.data', 'certificates') : process.env.SIGNATURE_DIR || path.join(process.cwd(), '.data', 'signatures');

export async function saveCertFile(kind: 'pdf' | 'sig', bytes: Uint8Array, ext: string): Promise<string> {
  const key = `${randomUUID()}.${ext}`;
  await mkdir(dir(kind), { recursive: true, mode: 0o700 });
  await writeFile(path.join(dir(kind), key), bytes, { mode: 0o600 });
  return key;
}

export async function readCertFile(kind: 'pdf' | 'sig', key: string): Promise<Buffer> {
  if (!KEY_RE.test(key)) throw new Error('bad_key');
  return readFile(path.join(dir(kind), key));
}

export async function removeCertFile(kind: 'pdf' | 'sig', key: string | null): Promise<void> {
  if (key && KEY_RE.test(key)) await rm(path.join(dir(kind), key), { force: true });
}
