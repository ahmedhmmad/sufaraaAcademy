'use client';

// زر «تنزيل PDF» (D139): يطلب الملف من الخادم وينزّله مباشرة، ويعرض «جارٍ إنشاء الملف…» ثم رسالة عربية إن تعذّر.
// يجاور رابط «نسخة PDF» (الطباعة من المتصفح) الذي يبقى بديلاً.
import { useState, type MouseEvent } from 'react';

export async function downloadPdf(target: string) {
  const res = await fetch(`/api/v1/pdf?path=${encodeURIComponent(target)}`);
  if (!res.ok) {
    const body = (await res.json().catch(() => null)) as { message_ar?: string } | null;
    throw new Error(body?.message_ar || 'تعذّر إنشاء الملف على الخادم، استعمل «نسخة PDF»');
  }
  const blob = await res.blob();
  const cd = res.headers.get('content-disposition') ?? '';
  const name = decodeURIComponent(/filename\*=UTF-8''([^;]+)/.exec(cd)?.[1] ?? 'تقرير.pdf');
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = name;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

export function PdfDownload({ path, className, label = 'تنزيل PDF', withForm = false }: { path: string; className?: string; label?: string; /** يضيف حقول النموذج المحيط (عدا kind) إلى المسار */ withForm?: boolean }) {
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  async function go(e: MouseEvent<HTMLButtonElement>) {
    let target = path;
    const form = withForm ? e.currentTarget.form : null;
    if (form) {
      const q = new URLSearchParams();
      for (const [k, v] of new FormData(form)) if (k !== 'kind' && typeof v === 'string' && v) q.set(k, v);
      if (q.size) target = `${path}${path.includes('?') ? '&' : '?'}${q.toString()}`;
    }
    setBusy(true);
    setErr(null);
    try {
      await downloadPdf(target);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <span className="inline-flex flex-col">
      <button type="button" onClick={go} disabled={busy} className={className ?? 'inline-flex h-11 items-center rounded-xl bg-navy px-4 text-sm font-bold text-white hover:bg-navy-900 disabled:opacity-60'}>
        {busy ? 'جارٍ إنشاء الملف…' : label}
      </button>
      {err ? (
        <span role="alert" className="mt-1 max-w-64 text-xs font-bold text-bad-fg">
          {err}
        </span>
      ) : null}
    </span>
  );
}
