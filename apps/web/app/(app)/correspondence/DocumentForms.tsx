'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** رفع وثيقة (محضر/تعميم/خطة) إلى الأرشيف: الملف يُرسل إلى مسار الخادم الذي يتحقق من الصلاحية والنوع والحجم */
export function UploadForm({ categories, centers }: { categories: { value: string; label: string }[]; centers: { id: string; name: string }[] }) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const res = await fetch('/api/v1/archive/upload', { method: 'POST', body: new FormData(e.currentTarget) });
      if (!res.ok) {
        const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
        setError(j.message_ar ?? 'تعذّر الرفع');
        return;
      }
      setOpen(false);
      router.refresh();
    } catch {
      setError('تعذّر الاتصال بالخادم');
    } finally {
      setBusy(false);
    }
  }

  if (!open)
    return (
      <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
        رفع وثيقة
      </button>
    );
  return (
    <Card title="رفع وثيقة جديدة" className="w-full">
      <form onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
        {categories.length > 1 ? (
          <Field label="النوع" htmlFor="up-cat">
            <select id="up-cat" name="category" className={inputCls} defaultValue={categories[0]!.value}>
              {categories.map((c) => (
                <option key={c.value} value={c.value}>
                  {c.label}
                </option>
              ))}
            </select>
          </Field>
        ) : (
          <input type="hidden" name="category" value={categories[0]!.value} />
        )}
        <Field label="العنوان" htmlFor="up-title">
          <input id="up-title" name="title" required minLength={2} maxLength={200} className={inputCls} />
        </Field>
        <Field label="التاريخ" htmlFor="up-date">
          <input id="up-date" name="doc_date" type="date" defaultValue={new Date().toISOString().slice(0, 10)} className={inputCls} />
        </Field>
        <Field label="من يطّلع عليها" htmlFor="up-aud">
          <select id="up-aud" name="audience" defaultValue="supervisors" className={inputCls}>
            <option value="management">الإدارة فقط</option>
            <option value="supervisors">الإدارة والمشرفون</option>
            <option value="all_staff">كل الطاقم</option>
          </select>
        </Field>
        <Field label="المركز (اختياري)" htmlFor="up-center" hint="اتركه فارغاً لتكون عامة على الأكاديمية">
          <select id="up-center" name="center_id" defaultValue="" className={inputCls}>
            <option value="">كل الأكاديمية</option>
            {centers.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="وسوم (اختيارية)" htmlFor="up-tags" hint="افصل بفاصلة">
          <input id="up-tags" name="tags" maxLength={200} className={inputCls} />
        </Field>
        <div className="sm:col-span-2">
          <Field label="ملخص (اختياري)" htmlFor="up-summary">
            <input id="up-summary" name="summary" maxLength={2000} className={inputCls} />
          </Field>
        </div>
        <div className="sm:col-span-2">
          <Field label="الملف" htmlFor="up-file" hint="PDF أو Word أو Excel أو صورة، حتى 15 ميجابايت">
            <input id="up-file" name="file" type="file" required accept=".pdf,.doc,.docx,.xls,.xlsx,.png,.jpg,.jpeg,.webp" className={`${inputCls} py-2`} />
          </Field>
        </div>
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy}>
            {busy ? 'جارٍ الرفع…' : 'رفع وحفظ'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إلغاء
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}

/** أزرار الوثيقة: عرض، تنزيل، معاينة داخل الصفحة (تُحمَّل عند الطلب فقط)، وأرشفة/إلغاء الأرشفة للمخوَّلين */
export function DocActions({ id, status, mime, canManage }: { id: string; status: string; mime: string; canManage: boolean }) {
  const { busy, error, ready, run } = useAction();
  const [preview, setPreview] = useState(false);
  const previewable = mime === 'application/pdf' || mime.startsWith('image/');
  const url = `/api/v1/archive/${id}/file`;
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        {previewable ? (
          <button type="button" className={btnGhost} aria-expanded={preview} onClick={() => setPreview((v) => !v)}>
            {preview ? 'إخفاء المعاينة' : 'معاينة'}
          </button>
        ) : null}
        <a href={url} target="_blank" rel="noreferrer" className={btnGhost}>
          فتح
        </a>
        <a href={`${url}?download=1`} className={btnGhost}>
          تنزيل
        </a>
        {canManage ? (
          <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('set_document_status', { p_id: id, p_status: status === 'active' ? 'archived' : 'active' }))}>
            {busy ? '…' : status === 'active' ? 'أرشفة' : 'إلغاء الأرشفة'}
          </button>
        ) : null}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {preview ? (
        mime.startsWith('image/') ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={url} alt="معاينة الوثيقة" className="max-h-[32rem] w-full rounded-xl border border-line object-contain" loading="lazy" />
        ) : (
          <iframe src={url} title="معاينة الوثيقة" className="h-[32rem] w-full rounded-xl border border-line" loading="lazy" />
        )
      ) : null}
    </div>
  );
}
