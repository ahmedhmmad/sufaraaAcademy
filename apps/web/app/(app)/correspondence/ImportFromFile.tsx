'use client';

// «استيراد من ملف» في محرّر الكتاب (spec/85): Word أو Excel أو CSV أو PDF ← نص بعلامات المحرّر نفسها يُدرج عند المؤشر أو بدل النص.
// الخادم يحوّل الملف ولا يحفظه؛ وهنا يختار الكاتب الجداول وأعمدتها (15 على الأكثر)، وتُرفع صور Word لمسودة الكتاب بمسار الصور القائم.
import { useRef, useState } from 'react';
import { btnGhost, btnPrimary, Notice } from '@/components/ui';
import { LETTER_LIMITS, letterBodyText } from '@/lib/letters';
import { constantCols, defaultChoice, finalizeImport, tableWidth, type TableChoice } from '@/lib/letter-import/finalize';
import type { ImportResult } from '@/lib/letter-import/types';

export interface UploadedImage {
  id: string;
  n: number;
  file_name: string;
  width: 'full' | 'half';
  caption: string | null;
}

const KIND_LABEL = { docx: 'Word', xlsx: 'Excel', csv: 'CSV', pdf: 'PDF' } as const;

function b64ToBytes(b64: string): Uint8Array<ArrayBuffer> {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export function ImportFromFile({
  letterId,
  imagesCount,
  bodyBlocks,
  className,
  onInsert,
}: {
  letterId: string | null;
  imagesCount: number;
  /** عدد كتل النص الحالي (لحد 300 عند الإدراج) */
  bodyBlocks: number;
  className: string;
  onInsert: (text: string, mode: 'insert' | 'replace', images: UploadedImage[]) => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [file, setFile] = useState<string>('');
  const [res, setRes] = useState<ImportResult | null>(null);
  const [choices, setChoices] = useState<Map<number, TableChoice>>(new Map());
  const [mode, setMode] = useState<'insert' | 'replace'>('insert');
  const [notes, setNotes] = useState<string[]>([]);

  function reset() {
    setRes(null);
    setChoices(new Map());
    setFile('');
    if (input.current) input.current.value = '';
  }

  async function pick(f: File | undefined) {
    if (!f) return;
    setErr(null);
    setNotes([]);
    setBusy('جارٍ قراءة الملف…');
    try {
      const fd = new FormData();
      fd.set('file', f);
      if (letterId) fd.set('letter', letterId);
      const r = await fetch('/api/v1/letters/import', { method: 'POST', body: fd });
      const body = (await r.json().catch(() => null)) as (ImportResult & { message_ar?: string }) | null;
      if (!r.ok || !body) {
        setErr(body?.message_ar ?? 'تعذّرت قراءة الملف');
        if (input.current) input.current.value = '';
        return;
      }
      const ch = new Map<number, TableChoice>();
      body.blocks.forEach((b, i) => b.t === 'tbl' && ch.set(i, defaultChoice(b.rows, b.title)));
      setChoices(ch);
      setFile(f.name);
      setMode(bodyBlocks ? 'insert' : 'replace');
      setRes(body);
    } finally {
      setBusy(null);
    }
  }

  async function apply() {
    if (!res) return;
    if (mode === 'replace' && bodyBlocks && !window.confirm('يُستبدل نص الكتاب الحالي كله بمحتوى الملف. متابعة؟')) return;
    setErr(null);
    const warn: string[] = [];
    const uploaded: UploadedImage[] = [];
    const imageN = new Map<number, number>();
    // الصور المستعملة في النص فقط، بترتيبها، وضمن الحد المتبقي
    const used = res.blocks.flatMap((b) => (b.t === 'img' ? [b.k] : []));
    const room = LETTER_LIMITS.images - imagesCount;
    if (used.length && letterId) {
      if (used.length > room) warn.push(`${used.length - Math.max(0, room)} صورة فوق حد الكتاب (${LETTER_LIMITS.images}) لم تُدرج`);
      let failed = 0;
      for (const k of used.slice(0, Math.max(0, room))) {
        const img = res.images.find((i) => i.k === k);
        if (!img) continue;
        setBusy(`جارٍ رفع الصورة ${uploaded.length + 1} من ${Math.min(used.length, room)}…`);
        const fd = new FormData();
        fd.set('file', new File([b64ToBytes(img.data)], `import-${k}.${img.ext}`, { type: img.mime }));
        const r = await fetch(`/api/v1/letters/${letterId}/images`, { method: 'POST', body: fd });
        const body = (await r.json().catch(() => null)) as UploadedImage | null;
        if (r.ok && body) {
          uploaded.push(body);
          imageN.set(k, body.n);
        } else failed++;
      }
      if (failed) warn.push(`تعذّر رفع ${failed} صورة`);
      setBusy(null);
    }
    const out = finalizeImport(res.blocks, choices, imageN, mode === 'replace' ? LETTER_LIMITS.blocks : LETTER_LIMITS.blocks - bodyBlocks);
    onInsert(letterBodyText(out.blocks), mode, uploaded);
    setNotes([...warn, ...out.warnings]);
    reset();
  }

  const tables = res ? res.blocks.flatMap((b, i) => (b.t === 'tbl' ? [{ i, b }] : [])) : [];
  const counts = res
    ? { p: res.blocks.filter((b) => b.t !== 'tbl' && b.t !== 'img').length, t: tables.length, img: res.blocks.filter((b) => b.t === 'img').length }
    : null;
  const bad = tables.some(({ i }) => {
    const c = choices.get(i);
    return c?.include && (c.cols.length === 0 || c.cols.length > LETTER_LIMITS.cols);
  });
  const setChoice = (i: number, c: TableChoice) => setChoices(new Map(choices).set(i, c));

  return (
    <>
      <label className={`${className} cursor-pointer ${busy ? 'pointer-events-none opacity-50' : ''}`} title="Word (.docx) أو Excel (.xlsx) أو CSV أو PDF، حتى 10 ميجابايت">
        {busy && !res ? 'جارٍ القراءة…' : 'استيراد من ملف'}
        <input
          ref={input}
          type="file"
          accept=".docx,.xlsx,.csv,.pdf,application/pdf,application/vnd.openxmlformats-officedocument.wordprocessingml.document,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet,text/csv"
          className="hidden"
          disabled={!!busy}
          onChange={(e) => void pick(e.target.files?.[0])}
        />
      </label>
      {err ? (
        <div className="basis-full">
          <Notice kind="error">{err}</Notice>
        </div>
      ) : null}
      {notes.length ? (
        <div className="basis-full">
          <Notice>
            <ul className="list-disc space-y-0.5 ps-5">
              {notes.map((n) => (
                <li key={n}>{n}</li>
              ))}
            </ul>
          </Notice>
        </div>
      ) : null}
      {res && counts ? (
        <div className="basis-full space-y-3 rounded-xl border border-gold bg-white p-3" role="dialog" aria-label="استيراد من ملف">
          <div>
            <p className="font-extrabold text-navy">
              استيراد من {KIND_LABEL[res.kind]}: <bdi>{file}</bdi>
            </p>
            <p className="text-xs text-ink-muted">
              {counts.p} فقرة، و{counts.t} جدول{counts.img ? `، و${counts.img} صورة` : ''}. يُنقل المحتوى بشكل الأكاديمية: ألوان الملف وخطوطه وترويسته لا تُنقل. راجع المعاينة قبل الحفظ.
            </p>
          </div>
          {res.warnings.length ? (
            <Notice>
              <ul className="list-disc space-y-0.5 ps-5">
                {res.warnings.map((w) => (
                  <li key={w}>{w}</li>
                ))}
              </ul>
            </Notice>
          ) : null}
          {tables.length ? (
            <div className="space-y-2">
              <p className="text-sm font-bold text-gold-700">الجداول :</p>
              {tables.map(({ i, b }, n) => {
                const c = choices.get(i) ?? defaultChoice(b.rows, b.title);
                const width = tableWidth(b.rows);
                const head = b.rows[0] ?? [];
                return (
                  <div key={i} className="space-y-2 rounded-lg border border-line bg-navy-50 p-2">
                    <label className="flex items-center gap-2 text-sm font-bold text-navy">
                      <input type="checkbox" checked={c.include} onChange={(e) => setChoice(i, { ...c, include: e.target.checked })} />
                      {b.title || `جدول ${n + 1}`}
                      <span className="text-xs font-normal text-ink-muted">
                        ({b.rows.length} صف × {width} عمود)
                      </span>
                    </label>
                    {c.include && width > 1 ? (
                      <div className="space-y-1.5">
                        <p className={`text-xs ${c.cols.length > LETTER_LIMITS.cols ? 'font-bold text-bad-fg' : 'text-ink-muted'}`}>
                          {width > LETTER_LIMITS.cols
                            ? `الجدول أعرض من صفحة الكتاب: اختر ${LETTER_LIMITS.cols} عموداً على الأكثر (المختار ${c.cols.length})`
                            : 'الأعمدة (اضغط العمود لإخفائه أو إظهاره):'}
                          {constantCols(b.rows, b.title).length ? ' أُخفي افتراضياً العمود المكرر الذي يذكره عنوان الجدول.' : ''}
                        </p>
                        <div className="flex flex-wrap gap-1.5">
                          {Array.from({ length: width }, (_, col) => {
                            const sel = c.cols.includes(col);
                            return (
                              <button
                                key={col}
                                type="button"
                                aria-pressed={sel}
                                onClick={() => setChoice(i, { ...c, cols: sel ? c.cols.filter((x) => x !== col) : [...c.cols, col] })}
                                className={`rounded-full border px-2.5 py-0.5 text-xs font-bold ${sel ? 'border-gold bg-gold-soft text-navy' : 'border-line bg-white text-ink-muted'}`}
                              >
                                {head[col] || `عمود ${col + 1}`}
                              </button>
                            );
                          })}
                        </div>
                      </div>
                    ) : null}
                    {c.include && b.rows.length > LETTER_LIMITS.rows ? (
                      <p className="text-xs text-ink-muted">أطول من {LETTER_LIMITS.rows} صف: يُقسَّم إلى جداول متتابعة برأسه.</p>
                    ) : null}
                  </div>
                );
              })}
            </div>
          ) : null}
          {res.blocks.length ? (
            <div className="flex flex-wrap gap-4 text-sm text-navy">
              <label className="flex items-center gap-1.5">
                <input type="radio" name="imp-mode" checked={mode === 'insert'} onChange={() => setMode('insert')} />
                إدراج عند المؤشر
              </label>
              <label className="flex items-center gap-1.5">
                <input type="radio" name="imp-mode" checked={mode === 'replace'} onChange={() => setMode('replace')} />
                استبدال النص كله
              </label>
            </div>
          ) : null}
          <div className="flex flex-wrap items-center gap-2">
            {res.blocks.length ? (
              <button type="button" className={btnPrimary} disabled={!!busy || bad || tables.every(({ i }) => !choices.get(i)?.include) && counts.p + counts.img === 0} onClick={() => void apply()}>
                {busy ?? 'إدراج في النص'}
              </button>
            ) : null}
            <button type="button" className={btnGhost} disabled={!!busy} onClick={reset}>
              {res.blocks.length ? 'إلغاء' : 'إغلاق'}
            </button>
            {bad ? <span className="text-xs text-bad-fg">اختر من 1 إلى {LETTER_LIMITS.cols} عموداً لكل جدول مضمَّن</span> : null}
          </div>
        </div>
      ) : null}
    </>
  );
}
