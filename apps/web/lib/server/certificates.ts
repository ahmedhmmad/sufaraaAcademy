// إصدار الشهادة على الخادم (D91): بيانات الرسم (service_role) ← HTML ← PDF ← بصمة ← ختم Ed25519 ← حفظ ← إصدار في القاعدة.
// الإصدار مرة واحدة: القاعدة تقبل الإنهاء من حالة rendering وحدها، فمحاولة متزامنة ثانية تُحذف ملفها.
import { createAdminClient } from './admin-client';
import { certificateHtml, htmlToPdf, type RenderData } from './cert-render';
import { removeCertFile, saveCertFile } from './cert-files';
import { currentKeyId, sealPayload, sha256Hex, type SealPayload } from './seal';

export function verifyUrl(code: string): string {
  const base = (process.env.PUBLIC_APP_URL || process.env.NEXT_PUBLIC_APP_URL || '').replace(/\/$/, '');
  return `${base}/verify/${code}`;
}

export function sealFields(d: { serial: string; student_display_name: string; kind: string; related: string | null; issued_at: string; center_code: string; pdf_sha256: string; key_id: string }): SealPayload {
  return { serial: d.serial, student_display_name: d.student_display_name, kind: d.kind, related: d.related, issued_at: d.issued_at, center_code: d.center_code, pdf_sha256: d.pdf_sha256, key_id: d.key_id };
}

export async function issueCertificate(certId: string): Promise<{ ok: true } | { ok: false; reason: string }> {
  const admin = createAdminClient();
  const { data, error } = await admin.rpc('admin_certificate_render_data', { p_cert: certId });
  if (error || !data) return { ok: false, reason: 'not_found' };
  const d = data as RenderData & { status: string };
  if (d.status !== 'rendering') return { ok: false, reason: 'certificate_not_rendering' };
  const issuedAt = new Date();
  const pdf = await htmlToPdf(await certificateHtml(d, issuedAt, verifyUrl(d.verify_code)));
  const sha = sha256Hex(pdf);
  const keyId = currentKeyId();
  const related = (d.data.course ?? d.data.exam ?? null) as string | null;
  const seal = sealPayload(
    sealFields({ serial: d.serial, student_display_name: d.student, kind: d.template.kind, related, issued_at: issuedAt.toISOString(), center_code: d.center_code, pdf_sha256: sha, key_id: keyId }),
  );
  const key = await saveCertFile('pdf', pdf, 'pdf');
  const fin = await admin.rpc('admin_finalize_certificate', { p_cert: certId, p_pdf_key: key, p_sha256: sha, p_seal: seal, p_key_id: keyId, p_issued_at: issuedAt.toISOString() });
  if (fin.error) {
    await removeCertFile('pdf', key);
    return { ok: false, reason: 'certificate_not_rendering' };
  }
  // D126: إشعار من طُبع توقيعه في الشهادة، وتدقيق الاستعمال
  const used = d.signatures.filter((s) => s.signature_key && s.user_id).map((s) => s.user_id as string);
  if (used.length) await admin.rpc('admin_signature_used', { p_users: used, p_title: `شهادة ${d.serial}`, p_link: '/certificates', p_entity_type: 'certificate', p_entity_id: certId });
  return { ok: true };
}

/** إعادة إصدار شهادة صادرة بقالب جديد (spec/108): الرقم والرمز والتاريخ والموقّعون كما هي، ورسم وختم جديدان.
 *  لا يتغير شيء حتى ينجح الرسم: القاعدة تحفظ النسخة السابقة وتثبّت الجديدة في خطوة واحدة؛ وعند الفشل يُلغى الطلب المعلّق. */
export async function reissueCertificate(certId: string): Promise<{ ok: true } | { ok: false; reason: string }> {
  const admin = createAdminClient();
  const { data, error } = await admin.rpc('admin_certificate_render_data', { p_cert: certId });
  if (error || !data) return { ok: false, reason: 'not_found' };
  const d = data as RenderData & { status: string; reissue: boolean; issued_at: string | null };
  if (d.status !== 'issued' || !d.reissue || !d.issued_at) return { ok: false, reason: 'no_pending_reissue' };
  const issuedAt = new Date(d.issued_at);
  let key: string | null = null;
  try {
    const pdf = await htmlToPdf(await certificateHtml(d, issuedAt, verifyUrl(d.verify_code)));
    const sha = sha256Hex(pdf);
    const keyId = currentKeyId();
    const related = (d.data.course ?? d.data.exam ?? null) as string | null;
    const seal = sealPayload(
      sealFields({ serial: d.serial, student_display_name: d.student, kind: d.template.kind, related, issued_at: issuedAt.toISOString(), center_code: d.center_code, pdf_sha256: sha, key_id: keyId }),
    );
    key = await saveCertFile('pdf', pdf, 'pdf');
    const fin = await admin.rpc('admin_finalize_certificate_reissue', { p_cert: certId, p_pdf_key: key, p_sha256: sha, p_seal: seal, p_key_id: keyId });
    if (fin.error) {
      await removeCertFile('pdf', key);
      return { ok: false, reason: 'no_pending_reissue' };
    }
  } catch (e) {
    if (key) await removeCertFile('pdf', key).catch(() => undefined);
    await admin.rpc('admin_cancel_certificate_reissue', { p_cert: certId });
    throw e;
  }
  const used = d.signatures.filter((s) => s.signature_key && s.user_id).map((s) => s.user_id as string);
  if (used.length) await admin.rpc('admin_signature_used', { p_users: used, p_title: `شهادة ${d.serial} (نسخة جديدة)`, p_link: '/certificates', p_entity_type: 'certificate', p_entity_id: certId });
  return { ok: true };
}
