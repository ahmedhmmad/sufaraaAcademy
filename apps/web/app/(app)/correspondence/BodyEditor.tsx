'use client';

// محرّر نص الكتاب والتعميم والمحضر المباشر (spec/86، يعدّل واجهة D143): يكتب فيه الكاتب ويرى الشكل المطبوع في المكان نفسه كما في Word
// (عريض، تسطير، توسيط، عنوان، قوائم، جدول بخلاياه، صورة في مكانها)، بلا علامات في النص. المحرّر واجهة فقط: يقرأ كتل الكتاب
// (letters.body) ويكتبها بالشكل نفسه (lib/letters-doc.ts)، فالخادم والـPDF والجوال والكتب القائمة كما هي.
// الصور (20 على الأكثر، D199) تُرفع للمسودة المحفوظة وتوضع عند المؤشر، و«استيراد من ملف» (spec/85) يُدرج محتوى الملف في المحرّر.
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { EditorContent, useEditor, useEditorState, type Editor, type JSONContent } from '@tiptap/react';
import { btnGhost, Notice } from '@/components/ui';
import { BRAND } from '@/lib/brand';
import { rpc } from '@/lib/client-api';
import { LETTER_CONTENT_WIDTH_PX, LETTER_LIMITS, letterBodyCss, parseLetterBody, type LetterBlock } from '@/lib/letters';
import { blocksToDoc, docToBlocks, usedImageNumbers, type DocNode } from '@/lib/letters-doc';
import { ImportFromFile, type UploadedImage } from './ImportFromFile';
import { cleanPastedHtml, ImagesCtx, letterExtensions, type ImagesApi, type LetterImage } from './editor/extensions';
import { EdIcon } from './editor/icons';

const EDITOR_CSS = `
.lt-editor { font-family: 'Times New Roman', Amiri, serif; font-size: 15px; line-height: 1.7; color: ${BRAND.ink}; outline: none; }
.lt-editor h1, .lt-editor h2, .lt-editor h3 { font-size: 16px; font-weight: 700; margin: 10px 0 4px; color: ${BRAND.navy}; }
.lt-editor p { margin: 0 0 6px; text-align: justify; }
.lt-editor ol { margin: 0 0 6px; padding-inline-start: 28px; list-style: decimal; }
.lt-editor li { margin-bottom: 3px; }
.lt-editor li p { margin: 0; text-align: justify !important; }
${letterBodyCss({ navy: BRAND.navy, gold: BRAND.gold, navyLight: BRAND.navyLight, inkMuted: BRAND.inkMuted }).replace(/\n(?=[.a-z])/g, '\n.lt-editor ')}
.lt-editor table.lt-tbl td, .lt-editor table.lt-tbl th { white-space: normal; position: relative; min-width: 3em; background: ${BRAND.white}; color: ${BRAND.navy}; font-weight: 700; }
.lt-editor table.lt-tbl td p, .lt-editor table.lt-tbl th p { margin: 0; text-align: center; }
.lt-editor table.lt-tbl tr:first-child > * { background: ${BRAND.gold}; font-weight: 800; }
.lt-editor table.lt-tbl tbody tr:nth-child(odd):not(:first-child) > * { background: ${BRAND.navyLight}; }
.lt-editor .selectedCell::after { content: ''; position: absolute; inset: 0; background: ${BRAND.gold}; opacity: 0.25; pointer-events: none; }
.lt-editor .ProseMirror-gapcursor::after { border-top-color: ${BRAND.navy}; }
`;

type Props = { value: LetterBlock[]; onChange: (v: LetterBlock[]) => void; letterId: string | null; label: string; hint: string; minutes: boolean };

export function BodyEditor({ value, onChange, letterId, label, hint, minutes }: Props) {
  const [images, setImages] = useState<LetterImage[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [uploading, setUploading] = useState(false);
  const changeRef = useRef(onChange);
  changeRef.current = onChange;

  const editor = useEditor({
    immediatelyRender: false,
    extensions: letterExtensions,
    // الكتل عند الفتح فقط؛ بعدها المحرّر مصدر النص
    content: blocksToDoc(value) as JSONContent,
    editorProps: {
      attributes: { id: 'lt-b', dir: 'rtl', class: `lt-editor ${minutes ? 'min-h-48' : 'min-h-80'}`, role: 'textbox', 'aria-multiline': 'true', 'aria-label': label },
      transformPastedHTML: cleanPastedHtml,
    },
    onUpdate: ({ editor: ed }) => changeRef.current(docToBlocks(ed.getJSON() as DocNode)),
  });

  useEffect(() => {
    if (!letterId) return;
    void rpc<LetterImage[]>('letter_images', { p_letter: letterId }).then((r) => r.ok && setImages(r.data ?? []));
  }, [letterId]);

  const insertImage = (n: number) => editor?.chain().focus().insertContent({ type: 'letterImage', attrs: { n } }).run();

  async function upload(file: File | undefined) {
    if (!file || !letterId) return;
    setErr(null);
    setUploading(true);
    try {
      const fd = new FormData();
      fd.set('file', file);
      const res = await fetch(`/api/v1/letters/${letterId}/images`, { method: 'POST', body: fd });
      const body = (await res.json().catch(() => null)) as (LetterImage & { message_ar?: string }) | null;
      if (!res.ok || !body) return setErr(body?.message_ar ?? 'تعذّر رفع الصورة');
      setImages((x) => [...x, body].sort((p, q) => p.n - q.n));
      insertImage(body.n);
    } finally {
      setUploading(false);
    }
  }

  const api = useMemo<ImagesApi>(
    () => ({
      byN: new Map(images.map((i) => [i.n, i])),
      update: async (img, p) => {
        const next = { ...img, ...p };
        setImages((x) => x.map((i) => (i.id === img.id ? next : i)));
        const r = await rpc('set_letter_image', { p_image: img.id, p_width: next.width, p_caption: next.caption ?? '' });
        if (!r.ok) setErr(r.message);
      },
      removeFile: async (img) => {
        const res = await fetch(`/api/v1/letter-images/${img.id}`, { method: 'DELETE' });
        if (!res.ok) {
          setErr('تعذّر حذف الصورة');
          return false;
        }
        setImages((x) => x.filter((i) => i.id !== img.id));
        return true;
      },
    }),
    [images],
  );

  /** محتوى ملف مستورد (spec/85): نص بعلامات المحرّر ← كتل ← مستند، عند المؤشر أو بدل النص كله */
  function imported(text: string, mode: 'insert' | 'replace', added: UploadedImage[]) {
    if (added.length) setImages((x) => [...x, ...added].sort((p, q) => p.n - q.n));
    if (!text || !editor) return;
    const doc = blocksToDoc(parseLetterBody(text)) as JSONContent;
    if (mode === 'replace') editor.chain().focus().setContent(doc, { emitUpdate: true }).run();
    else editor.chain().focus().insertContent(doc.content ?? []).run();
  }

  const used = usedImageNumbers(value);
  const unused = images.filter((i) => !used.has(i.n));
  const imagesFull = images.length >= LETTER_LIMITS.images;

  return (
    <div className="space-y-2">
      <style>{EDITOR_CSS}</style>
      <label htmlFor="lt-b" className="block text-sm font-bold text-navy" onClick={() => editor?.commands.focus()}>
        {label}
      </label>
      <div className="overflow-hidden rounded-xl border border-line bg-navy-50 focus-within:border-gold">
        {editor ? (
          <Toolbar editor={editor}>
            {letterId ? (
              <label className={`${toolCls} cursor-pointer gap-1.5 px-2.5 ${imagesFull || uploading ? 'pointer-events-none opacity-40' : ''}`} title={imagesFull ? `الحد ${LETTER_LIMITS.images} صورة` : 'إدراج صورة عند المؤشر (JPG أو PNG أو WebP)'}>
                {EdIcon.image}
                <span className="text-xs font-bold">{uploading ? 'جارٍ الرفع…' : 'صورة'}</span>
                <input type="file" accept="image/jpeg,image/png,image/webp" className="hidden" disabled={imagesFull || uploading} onChange={(e) => { void upload(e.target.files?.[0]); e.target.value = ''; }} />
              </label>
            ) : (
              <span className={`${toolCls} cursor-not-allowed gap-1.5 px-2.5 opacity-40`} title="احفظ المسودة أولاً لإدراج الصور">
                {EdIcon.image}
                <span className="text-xs font-bold">صورة</span>
              </span>
            )}
            <ImportFromFile letterId={letterId} imagesCount={images.length} bodyBlocks={value.length} className={`${toolCls} cursor-pointer px-2.5 text-xs font-bold`} onInsert={imported} />
          </Toolbar>
        ) : (
          <div className="h-12 border-b border-line bg-white" />
        )}
        <ImagesCtx.Provider value={api}>
          {/* الورقة: بعرض المنطقة الآمنة في A4 تقريباً، فما يراه الكاتب قريب مما يُطبع */}
          <div className="max-h-[75vh] overflow-auto px-2 py-4 sm:px-4" onClick={(e) => e.target === e.currentTarget && editor?.commands.focus('end')}>
            <div className="relative mx-auto rounded-lg bg-white px-5 py-6 shadow-sm ring-1 ring-line sm:px-8" style={{ maxWidth: LETTER_CONTENT_WIDTH_PX + 64 }}>
              {editor && value.length === 0 && editor.isEmpty ? (
                <p className="pointer-events-none absolute inset-x-5 top-6 text-[15px] text-ink-muted/70 sm:inset-x-8" style={{ fontFamily: "'Times New Roman', Amiri, serif" }}>
                  {minutes ? 'اكتب ما دار في الاجتماع…' : 'اكتب نص الكتاب هنا…'}
                </p>
              ) : null}
              <EditorContent editor={editor} />
            </div>
          </div>
        </ImagesCtx.Provider>
        <div className="flex flex-wrap items-center justify-between gap-2 border-t border-line bg-white px-3 py-1.5 text-xs text-ink-muted">
          <span className={value.length > LETTER_LIMITS.blocks ? 'font-bold text-bad-fg' : ''}>
            {value.length} من {LETTER_LIMITS.blocks} فقرة{value.length > LETTER_LIMITS.blocks ? ' — تجاوزت الحد' : ''}
          </span>
          <span>
            الصور: {images.length} من {LETTER_LIMITS.images}
          </span>
        </div>
      </div>
      <p className="text-xs text-ink-muted">{hint}</p>
      {unused.length ? (
        <div className="space-y-1.5 rounded-xl border border-line bg-white p-2">
          <p className="text-xs font-bold text-gold-700">صور مرفوعة ليست في النص (لا تظهر في الكتاب) :</p>
          <div className="flex flex-wrap gap-2">
            {unused.map((img) => (
              <div key={img.id} className="flex items-center gap-2 rounded-lg border border-line p-1.5">
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img src={`/api/v1/letter-images/${img.id}`} alt="" className="h-10 w-14 rounded object-cover" />
                <button type="button" className={btnGhost} onClick={() => insertImage(img.n)}>
                  إدراج عند المؤشر
                </button>
                <button type="button" className={btnGhost} onClick={() => window.confirm(`حذف الصورة ${img.n} نهائياً؟`) && void api.removeFile(img)}>
                  حذف
                </button>
              </div>
            ))}
          </div>
        </div>
      ) : null}
      {err ? <Notice kind="error">{err}</Notice> : null}
    </div>
  );
}

const toolCls = 'inline-flex h-9 min-w-9 items-center justify-center rounded-lg text-navy transition hover:bg-navy-50 disabled:pointer-events-none disabled:opacity-40';

function Tool({ on, active, disabled, title, children, wide }: { on: () => void; active?: boolean; disabled?: boolean; title: string; children: ReactNode; wide?: boolean }) {
  return (
    <button
      type="button"
      title={title}
      aria-label={title}
      aria-pressed={active}
      disabled={disabled}
      // لا يُفقد التحديد في المحرّر عند الضغط
      onMouseDown={(e) => e.preventDefault()}
      onClick={on}
      className={`${toolCls} ${wide ? 'gap-1 px-2 text-xs font-bold' : ''} ${active ? 'bg-gold-soft text-gold-700 ring-1 ring-gold' : ''}`}
    >
      {children}
    </button>
  );
}

const Sep = () => <span className="mx-0.5 h-6 w-px self-center bg-line" aria-hidden="true" />;

function Toolbar({ editor, children }: { editor: Editor; children: ReactNode }) {
  const s = useEditorState({
    editor,
    selector: ({ editor: e }) => ({
      bold: e.isActive('bold'),
      underline: e.isActive('underline'),
      center: e.isActive({ textAlign: 'center' }),
      heading: e.isActive('heading'),
      ol: e.isActive('orderedList'),
      ul: e.isActive('bulletList'),
      table: e.isActive('table'),
      image: e.isActive('letterImage'),
      undo: e.can().undo(),
      redo: e.can().redo(),
      ...tableSize(e),
    }),
  });
  const c = () => editor.chain().focus();
  return (
    <div className="sticky top-0 z-10 max-h-[70vh] overflow-auto border-b border-line bg-white">
      <div className="flex flex-wrap items-center gap-0.5 px-2 py-1.5" role="toolbar" aria-label="تنسيق النص">
        <Tool title="تراجع (Ctrl+Z)" disabled={!s.undo} on={() => c().undo().run()}>{EdIcon.undo}</Tool>
        <Tool title="إعادة (Ctrl+Y)" disabled={!s.redo} on={() => c().redo().run()}>{EdIcon.redo}</Tool>
        <Sep />
        <select
          aria-label="نوع السطر"
          value={s.heading ? 'h' : 'p'}
          disabled={s.table || s.image}
          onChange={(e) => (e.target.value === 'h' ? c().setHeading({ level: 3 }).run() : c().setParagraph().run())}
          className="h-9 rounded-lg border border-line bg-white px-2 text-sm font-bold text-navy focus:border-gold focus:outline-none disabled:opacity-40"
        >
          <option value="p">فقرة</option>
          <option value="h">عنوان</option>
        </select>
        <Sep />
        <Tool title="عريض (Ctrl+B)" active={s.bold} on={() => c().toggleBold().run()}>{EdIcon.bold}</Tool>
        <Tool title="تسطير (Ctrl+U)" active={s.underline} on={() => c().toggleUnderline().run()}>{EdIcon.underline}</Tool>
        <Tool title="توسيط السطر (Ctrl+E)" active={s.center} disabled={s.table || s.ol || s.ul} on={() => (s.center ? c().unsetTextAlign().run() : c().setTextAlign('center').run())}>
          {EdIcon.center}
        </Tool>
        <Sep />
        <Tool title="قائمة مرقّمة" active={s.ol} disabled={s.table} on={() => c().toggleOrderedList().run()}>{EdIcon.olist}</Tool>
        <Tool title="قائمة نقطية" active={s.ul} disabled={s.table} on={() => c().toggleBulletList().run()}>{EdIcon.ulist}</Tool>
        <Sep />
        <TablePicker disabled={s.table} onPick={(rows, cols) => c().insertTable({ rows, cols, withHeaderRow: false }).run()} />
        {children}
      </div>
      {s.table ? (
        <div className="flex flex-wrap items-center gap-1 border-t border-line bg-gold-soft px-2 py-1" role="toolbar" aria-label="أدوات الجدول">
          <span className="px-1 text-xs font-bold text-gold-700">الجدول ({s.rows} × {s.cols}) :</span>
          <Tool wide title="صف فوق" disabled={s.rows >= LETTER_LIMITS.rows} on={() => c().addRowBefore().run()}>+ صف فوق</Tool>
          <Tool wide title="صف تحت" disabled={s.rows >= LETTER_LIMITS.rows} on={() => c().addRowAfter().run()}>+ صف تحت</Tool>
          <Tool wide title="عمود يمين" disabled={s.cols >= LETTER_LIMITS.cols} on={() => c().addColumnBefore().run()}>+ عمود يمين</Tool>
          <Tool wide title="عمود يسار" disabled={s.cols >= LETTER_LIMITS.cols} on={() => c().addColumnAfter().run()}>+ عمود يسار</Tool>
          <Sep />
          <Tool wide title="حذف الصف" on={() => c().deleteRow().run()}>− الصف</Tool>
          <Tool wide title="حذف العمود" on={() => c().deleteColumn().run()}>− العمود</Tool>
          <Tool wide title="حذف الجدول" on={() => c().deleteTable().run()}>
            {EdIcon.trash}
            <span>الجدول</span>
          </Tool>
          <span className="px-1 text-xs text-ink-muted">أول صف رأس الجدول · Tab للخلية التالية</span>
        </div>
      ) : null}
    </div>
  );
}

/** أبعاد الجدول الذي فيه المؤشر */
function tableSize(e: Editor): { rows: number; cols: number } {
  const { $from } = e.state.selection;
  for (let d = $from.depth; d > 0; d--) {
    const node = $from.node(d);
    if (node.type.name === 'table') {
      let cols = 0;
      node.firstChild?.forEach((cell) => (cols += Number(cell.attrs.colspan) || 1));
      return { rows: node.childCount, cols };
    }
  }
  return { rows: 0, cols: 0 };
}

/** اختيار أبعاد الجدول بالمرور على الشبكة كما في Word */
function TablePicker({ disabled, onPick }: { disabled: boolean; onPick: (rows: number, cols: number) => void }) {
  const [open, setOpen] = useState(false);
  const [hover, setHover] = useState<[number, number]>([2, 3]);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => !box.current?.contains(e.target as globalThis.Node) && setOpen(false);
    document.addEventListener('mousedown', close);
    return () => document.removeEventListener('mousedown', close);
  }, [open]);
  const R = 8;
  const C = 8;
  return (
    <div ref={box} className="relative">
      <Tool title="إدراج جدول" disabled={disabled} active={open} on={() => setOpen(!open)}>
        {EdIcon.table}
      </Tool>
      {open ? (
        <div className="absolute start-0 top-10 z-20 rounded-xl border border-line bg-white p-2 shadow-lg" role="dialog" aria-label="أبعاد الجدول">
          <div className="grid gap-0.5" style={{ gridTemplateColumns: `repeat(${C}, 1.25rem)` }} onMouseDown={(e) => e.preventDefault()}>
            {Array.from({ length: R * C }, (_, i) => {
              const r = Math.floor(i / C) + 1;
              const col = (i % C) + 1;
              const on = r <= hover[0] && col <= hover[1];
              return (
                <button
                  key={i}
                  type="button"
                  aria-label={`${r} صف × ${col} عمود`}
                  onMouseEnter={() => setHover([r, col])}
                  onFocus={() => setHover([r, col])}
                  onClick={() => {
                    onPick(r, col);
                    setOpen(false);
                  }}
                  className={`h-5 w-5 rounded-sm border ${on ? (r === 1 ? 'border-gold bg-gold' : 'border-gold bg-gold-soft') : 'border-line bg-white'}`}
                />
              );
            })}
          </div>
          <p className="mt-1.5 text-center text-xs font-bold text-navy">
            {hover[0]} صف × {hover[1]} عمود
          </p>
          <p className="text-center text-[11px] text-ink-muted">يمكن إضافة صفوف وأعمدة بعد الإدراج</p>
        </div>
      ) : null}
    </div>
  );
}
