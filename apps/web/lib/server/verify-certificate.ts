// التحقق العام من شهادة (BR-6.3–6.6): القراءة عبر service_role (صفحة بلا دخول)، وإعادة بناء الحمولة من القاعدة والتحقق بالمفتاح العام.
import { createAdminClient } from './admin-client';
import { sealFields } from './certificates';
import { verifySeal } from './seal';

export interface VerifyResult {
  serial: string;
  status: 'issued' | 'revoked';
  kind: string;
  title: string;
  student: string | null;
  name_hidden: boolean;
  related: string | null;
  center: string;
  issued_at: string;
  revoked_at: string | null;
  revoke_reason: string | null;
  pdf_sha256: string;
  replaced_by: { serial: string; code: string } | null;
  previous: { pdf_sha256: string; replaced_at: string }[];
  seal_valid: boolean;
}

export async function verifyCertificate(code: string): Promise<VerifyResult | null> {
  if (!/^[A-Za-z2-7]{26}$/.test(code)) return null;
  const { data } = await createAdminClient().rpc('admin_verify_certificate', { p_code: code });
  if (!data) return null;
  const d = data as VerifyResult & { seal: string; key_id: string; center_code: string; student_display_name: string };
  const seal_valid = verifySeal(
    sealFields({
      serial: d.serial,
      student_display_name: d.student_display_name,
      kind: d.kind,
      related: d.related,
      issued_at: new Date(d.issued_at).toISOString(),
      center_code: d.center_code,
      pdf_sha256: d.pdf_sha256,
      key_id: d.key_id,
    }),
    d.seal,
  );
  return {
    serial: d.serial, status: d.status, kind: d.kind, title: d.title, student: d.student, name_hidden: d.name_hidden, related: d.related,
    center: d.center, issued_at: d.issued_at, revoked_at: d.revoked_at, revoke_reason: d.revoke_reason, pdf_sha256: d.pdf_sha256,
    replaced_by: d.replaced_by, previous: d.previous ?? [], seal_valid,
  };
}
