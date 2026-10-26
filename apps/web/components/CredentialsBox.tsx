'use client';

import { useState } from 'react';
import { btnGhost } from '@/components/ui';

/** يعرض كلمة المرور المؤقتة **مرة واحدة** بعد إنشاء حساب أو إعادة تعيين كلمة (D13/D31: لا بريد، تُسلَّم يدوياً). */
export function CredentialsBox({
  title,
  login,
  password,
  onClose,
}: {
  title: string;
  login?: string;
  password: string;
  onClose: () => void;
}) {
  const [copied, setCopied] = useState(false);

  async function copy() {
    const text = login ? `اسم الدخول: ${login}\nكلمة المرور المؤقتة: ${password}` : password;
    try {
      await navigator.clipboard.writeText(text);
      setCopied(true);
    } catch {
      setCopied(false); // الاستعاضة بالتحديد اليدوي
    }
  }

  return (
    <div role="status" className="rounded-xl border border-gold/60 bg-gold-soft p-4">
      <h3 className="mb-2 font-bold text-navy">{title}</h3>
      <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-sm">
        {login ? (
          <>
            <dt className="text-slate-600">اسم الدخول</dt>
            <dd dir="ltr" className="select-all text-left font-mono">{login}</dd>
          </>
        ) : null}
        <dt className="text-slate-600">كلمة المرور المؤقتة</dt>
        <dd dir="ltr" className="select-all text-left font-mono text-base font-bold">{password}</dd>
      </dl>
      <p className="mt-2 text-xs text-slate-700">
        تُعرض هذه الكلمة <strong>مرة واحدة فقط</strong> ولا تُرسل بأي وسيلة. سلّمها لصاحب الحساب مباشرة؛ سيُطلب منه تغييرها عند أول دخول.
      </p>
      <div className="mt-3 flex gap-2">
        <button type="button" className={btnGhost} onClick={copy}>
          {copied ? 'تم النسخ' : 'نسخ'}
        </button>
        <button type="button" className={btnGhost} onClick={onClose}>
          تم، أغلق
        </button>
      </div>
    </div>
  );
}
