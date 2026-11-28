// D196 (spec/83): نسخ Excel لما يُحذف بـ«حذف البيانات بين تاريخين»، على قرص الخادم في مجلد خاص (PURGE_DIR)
// لا يقدّمه أي مسار قراءة؛ تُحفظ دليلاً، ويُسجَّل مفتاحها في قيد التدقيق. المفاتيح عشوائية.
import { randomUUID } from 'node:crypto';
import { mkdir, stat, writeFile } from 'node:fs/promises';
import path from 'node:path';

export const SNAPSHOT_KEY_RE = /^[0-9a-f-]{36}\.xlsx$/;
const dir = () => process.env.PURGE_DIR || path.join(process.cwd(), '.data', 'purge-snapshots');

export async function savePurgeSnapshot(bytes: Uint8Array): Promise<string> {
  const key = `${randomUUID()}.xlsx`;
  await mkdir(dir(), { recursive: true, mode: 0o700 });
  await writeFile(path.join(dir(), key), bytes, { mode: 0o600 });
  return key;
}

export async function purgeSnapshotExists(key: string): Promise<boolean> {
  if (!SNAPSHOT_KEY_RE.test(key)) return false;
  return stat(path.join(dir(), key)).then((s) => s.isFile() && s.size > 0, () => false);
}
