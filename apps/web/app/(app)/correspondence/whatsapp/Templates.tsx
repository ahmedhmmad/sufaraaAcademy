'use client';
// قوالب الرسائل: بطاقة لكل قالب. قالب «تذكير بالرصد» يُعدَّل ولا يُحذف. وتعديل القالب لا يغيّر رسالة أُرسلت.
import { useState } from 'react';
import { ConfirmButton } from '@/components/ConfirmButton';
import { Notice, btnGhost, btnGold, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { FIELDS, FIELD_LABEL, textProblem, type WaTemplate } from '@/lib/wa-messages';

function TemplateCard({ t, canEdit, onDone }: { t: WaTemplate | null; canEdit: boolean; onDone?: () => void }) {
  const { busy, error, done, ready, run, setError } = useAction();
  const [title, setTitle] = useState(t?.title ?? '');
  const [body, setBody] = useState(t?.body ?? '');
  const dirty = title !== (t?.title ?? '') || body !== (t?.body ?? '');
  const id = t?.id ?? 'new';
  function save() {
    const problem = title.trim().length < 2 ? 'اكتب اسم القالب' : textProblem(body, 'template');
    if (problem) return setError(problem);
    void run(() => rpc('wa_save_template', { p_id: t?.id ?? null, p_title: title, p_body: body }), { success: 'حُفظ القالب', onOk: () => onDone?.() });
  }
  return (
    <section className="space-y-3 rounded-2xl border border-line bg-white p-4 shadow-card sm:p-5">
      <label className="block text-sm"><span className="mb-1 block font-bold text-gold-700">اسم القالب</span>
        <input value={title} onChange={(e) => setTitle(e.target.value)} maxLength={120} readOnly={!canEdit} className={inputCls} /></label>
      <label className="block text-sm"><span className="mb-1 block font-bold text-gold-700">النص</span>
        <textarea value={body} onChange={(e) => setBody(e.target.value)} rows={8} maxLength={2000} readOnly={!canEdit} aria-describedby={`f-${id}`}
          className="w-full rounded-xl border-[1.5px] border-line bg-white p-3.5 text-base leading-8 focus:border-gold focus:outline-none focus:ring-[3px] focus:ring-gold/20" /></label>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done && !dirty ? <Notice kind="success">{done}</Notice> : null}
      {canEdit ? (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" className={btnGold} disabled={!ready || busy || !dirty} onClick={save}>{busy ? 'جارٍ الحفظ…' : t ? 'حفظ' : 'إضافة القالب'}</button>
          {t && !t.code ? <ConfirmButton label="حذف" confirmLabel="تأكيد الحذف" action={() => rpc('wa_delete_template', { p_id: t.id })} /> : null}
          {t?.updated_by ? <span className="text-xs text-ink-muted">آخر من عدّله: {t.updated_by}</span> : null}
        </div>
      ) : null}
    </section>
  );
}

export function Templates({ list, canEdit }: { list: WaTemplate[]; canEdit: boolean }) {
  const [adding, setAdding] = useState(false);
  return (
    <div className="space-y-4">
      <details className="rounded-2xl border border-line bg-white p-4 text-sm shadow-card">
        <summary className="cursor-pointer font-bold text-navy">كيف أكتب قالباً يتغير لكل شخص؟</summary>
        <p className="mt-2 leading-7 text-ink-muted">اكتب الكلمة بين قوسين كما هي، ويضع النظام مكانها ما يخص كل مستلم. واترك «…» مكان ما ستكمله وقت الإرسال.</p>
        <ul className="mt-2 grid gap-1 sm:grid-cols-2 lg:grid-cols-3">
          {FIELDS.template.map((f) => <li key={f}><b className="text-navy">{`{${f}}`}</b> <span className="text-ink-muted">{FIELD_LABEL[f]}{['التفاصيل', 'من', 'إلى'].includes(f) ? ' (لتذكير الرصد فقط)' : f === 'الحلقة' ? ' (لا يصلح للعاملين)' : ''}</span></li>)}
        </ul>
      </details>
      {canEdit ? adding ? <TemplateCard t={null} canEdit onDone={() => setAdding(false)} /> : <button type="button" className={btnGhost} onClick={() => setAdding(true)}>+ قالب جديد</button> : null}
      <div className="grid gap-4 lg:grid-cols-2">
        {list.map((t) => <TemplateCard key={`${t.id}-${t.title}-${t.body}`} t={t} canEdit={canEdit} />)}
      </div>
    </div>
  );
}
