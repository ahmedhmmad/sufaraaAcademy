// إصدار الكتاب الرسمي (D124): رقم الأرشيف ورمز التحقق من القاعدة (بصلاحية المستخدم)، ثم الرسم والبصمة والختم والحفظ
// على الخادم (service_role)، ثم الإنهاء. عند أي فشل يُلغى الإصدار ويعود الكتاب مسودة ويُحرَّر رقمه.
import { createAdminClient } from './admin-client';
import { removeArchiveFile, saveArchiveFile } from './archive-files';
import { htmlToPdf } from './cert-render';
import { readCertFile } from './cert-files';
import { hijriLine, letterHtml, pdfPageCount, type LetterFont, type LetterRenderData } from './letter-render';
import { currentKeyId, sealPayload, sha256Hex, type SealPayload } from './seal';
import type { AcademyContacts } from '@/lib/contacts';

export function letterVerifyUrl(code: string): string {
  const base = (process.env.PUBLIC_APP_URL || process.env.NEXT_PUBLIC_APP_URL || '').replace(/\/$/, '');
  return `${base}/verify/letter/${code}`;
}

/** حمولة الختم بالحقول نفسها التي تختم بها الشهادات (serial = رقم الكتاب، related = الموقّعون) */
export function letterSealFields(d: { ref_number: string; title: string; subject: string | null; signers: string; issued_at: string; pdf_sha256: string; key_id: string }): SealPayload {
  return {
    serial: d.ref_number,
    student_display_name: [d.title, d.subject].filter(Boolean).join(' — '),
    kind: 'letter',
    related: d.signers,
    issued_at: d.issued_at,
    center_code: '',
    pdf_sha256: d.pdf_sha256,
    key_id: d.key_id,
  };
}

export const signersLine = (s: { name: string; title: string }[]) => s.map((x) => `${x.title}: ${x.name}`).join('؛ ');

/** خط الكتب المرفوع من الإعدادات (إن وُجد) */
export async function loadLetterFont(): Promise<LetterFont | null> {
  const { data } = await createAdminClient().rpc('admin_letter_font');
  const v = data as { regular?: { key: string; ext: string }; bold?: { key: string; ext: string } } | null;
  if (!v?.regular && !v?.bold) return null;
  const load = async (f?: { key: string; ext: string }) => (f ? { data: await readCertFile('sig', f.key), ext: f.ext } : null);
  return { regular: await load(v.regular), bold: await load(v.bold) };
}

/**
 * الرسم بحجم الخط المعتاد (14)، وإن كان تصغيره قليلاً (حتى 12.5) يوفّر صفحة، كأن تنتقل كتلة الختام والتوقيعات وحدها إلى
 * صفحة جديدة، فبالحجم الأصغر (طلب المالك 2026-11-18: «التوقيعات لا تظهر في صفحة منفردة، وإن كان ولابد يُصغَّر الخط قليلاً»).
 */
export async function renderLetterPdf(d: LetterRenderData, verifyUrl: string, contacts: AcademyContacts | null, font: LetterFont | null): Promise<Uint8Array> {
  // الحجم: 14، وأصغر قليلاً إن وفّر صفحة. ثم الرسم النهائي بالباركود في أسفل الصفحة الأخيرة فوق الذيل (لا يزيد الصفحات:
  // موضعه مطلق في صفحة معروفة العدد)
  const base = await htmlToPdf(await letterHtml(d, verifyUrl, contacts, font, 14), false);
  let pages = pdfPageCount(base);
  let size = 14;
  if (pages >= 2) {
    // التجارب الثلاث معاً (المتصفح مشترك) بدل التسلسل، ثم نختار أكبر حجم يوفّر صفحة
    const sizes = [13.5, 13, 12.5];
    const counts = await Promise.all(sizes.map(async (s) => pdfPageCount(await htmlToPdf(await letterHtml(d, verifyUrl, contacts, font, s), false))));
    const i = counts.findIndex((n) => n < pages);
    if (i >= 0) { pages = counts[i]!; size = sizes[i]!; }
  }
  return htmlToPdf(await letterHtml(d, verifyUrl, contacts, font, size, Math.max(pages, 1)), false);
}

export async function issueLetter(id: string, contacts: AcademyContacts | null): Promise<{ ok: true; ref: string } | { ok: false; reason: string }> {
  const admin = createAdminClient();
  const { data, error } = await admin.rpc('admin_letter_render_data', { p_id: id });
  if (error || !data) return { ok: false, reason: 'not_found' };
  const d = data as LetterRenderData & { status: string };
  if (d.status !== 'issuing') return { ok: false, reason: 'letter_not_issuing' };
  let key: string | null = null;
  try {
    const issuedAt = new Date();
    const pdf = await renderLetterPdf(d, letterVerifyUrl(d.verify_code), contacts, await loadLetterFont());
    const sha = sha256Hex(pdf);
    const keyId = currentKeyId();
    const seal = sealPayload(letterSealFields({ ref_number: d.ref_number, title: d.title, subject: d.subject, signers: signersLine(d.signers), issued_at: issuedAt.toISOString(), pdf_sha256: sha, key_id: keyId }));
    key = await saveArchiveFile(Buffer.from(pdf), 'pdf');
    const fin = await admin.rpc('admin_finalize_letter', {
      p_id: id, p_file_key: key, p_file_size: pdf.byteLength, p_sha: sha, p_seal: seal, p_key_id: keyId, p_issued_at: issuedAt.toISOString(), p_hijri: hijriLine(d.issued_on),
    });
    if (fin.error) throw new Error(fin.error.message);
    // D126: إشعار من طُبع توقيعه في المستند الصادر، وتدقيق الاستعمال
    const used = d.signers.filter((s) => s.signature_key && s.user_id).map((s) => s.user_id as string);
    if (used.length) await admin.rpc('admin_signature_used', { p_users: used, p_title: `${d.title} (${d.ref_number})`, p_link: d.kind === 'minutes' ? '/correspondence/minutes?tab=issued' : '/correspondence/circulars?tab=outbox', p_entity_type: 'letter', p_entity_id: id });
    return { ok: true, ref: d.ref_number };
  } catch (e) {
    if (key) await removeArchiveFile(key).catch(() => undefined);
    await admin.rpc('admin_abort_letter_issue', { p_id: id });
    throw e;
  }
}
