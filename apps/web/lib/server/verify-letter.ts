// التحقق العام من كتاب رسمي (D124): القراءة عبر service_role (صفحة بلا دخول)، وإعادة بناء حمولة الختم والتحقق بالمفتاح العام.
import { createAdminClient } from './admin-client';
import { letterSealFields, signersLine } from './letters';
import { verifySeal } from './seal';

export interface LetterVerify {
  ref_number: string;
  kind: 'circular' | 'letter' | 'warning' | 'attention';
  title: string;
  subject: string | null;
  status: 'issued' | 'cancelled';
  issued_on: string;
  hijri_date: string | null;
  cancel_reason: string | null;
  pdf_sha256: string;
  signers: { name: string; title: string; signed: boolean; honorific?: string | null }[];
  seal_valid: boolean;
}

export async function verifyLetter(code: string): Promise<LetterVerify | null> {
  if (!/^[A-Z2-7]{26}$/.test(code)) return null;
  const { data } = await createAdminClient().rpc('admin_verify_letter', { p_code: code });
  if (!data) return null;
  const d = data as Omit<LetterVerify, 'seal_valid'> & { seal: string; key_id: string; issued_at: string };
  const seal_valid = verifySeal(
    letterSealFields({ ref_number: d.ref_number, title: d.title, subject: d.subject, signers: signersLine(d.signers), issued_at: new Date(d.issued_at).toISOString(), pdf_sha256: d.pdf_sha256, key_id: d.key_id }),
    d.seal,
  );
  return { ...d, seal_valid };
}
