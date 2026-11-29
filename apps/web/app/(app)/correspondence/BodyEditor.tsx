'use client';

// محرّر نص الكتاب والتعميم والمحضر المباشر (spec/86، والتنسيق المتقدم D202 spec/87): يكتب فيه الكاتب ويرى الشكل المطبوع كما في Word:
// أنماط الفقرة والعناوين، والخط من قائمة الخطوط العربية وحجمه، وعريض ومائل وتسطير وشطب، ولون النص وتظليله بأي لون (D217)، والمحاذاة، والإزاحة، وتباعد الأسطر،
// والقوائم المتداخلة، والجدول بدمج الخلايا وتقسيمها ومحاذاتها وتظليلها، والصور، والخط الفاصل وفاصل الصفحة، والرموز، والبحث والاستبدال،
// ونسخ التنسيق، وملء الشاشة. المحرّر يقرأ كتل الكتاب (letters.body) ويكتبها (lib/letters-doc.ts).
import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { EditorContent, useEditor, useEditorState, type Editor, type JSONContent } from '@tiptap/react';
import type { Mark as PMMark } from '@tiptap/pm/model';
import { btnGhost, Notice } from '@/components/ui';
import { BRAND } from '@/lib/brand';
import { rpc } from '@/lib/client-api';
import {
  LETTER_CELL_BG,
  LETTER_COLORS,
  LETTER_CONTENT_WIDTH_PX,
  LETTER_HIGHLIGHTS,
  LETTER_LIMITS,
  LETTER_LINE_HEIGHTS,
  LETTER_SIZES,
  LETTER_STANDARD_HIGHLIGHTS,
  LETTER_STANDARD_TEXT_COLORS,
  letterBodyCss,
  parseLetterBody,
  type LetterBlock,
} from '@/lib/letters';
import { LETTER_FONTS, letterFontFaceCss, type LetterFontKey } from '@/lib/letter-fonts';
import { blocksToDoc, docToBlocks, usedImageNumbers, type DocNode } from '@/lib/letters-doc';
import { ImportFromFile, type UploadedImage } from './ImportFromFile';
import { cleanPastedHtml, ImagesCtx, letterExtensions, type ImagesApi, type LetterImage } from './editor/extensions';
import { EdIcon } from './editor/icons';

const EDITOR_CSS = `
.lt-editor { font-family: 'Times New Roman', Amiri, serif; font-size: 15px; line-height: 1.7; color: ${BRAND.ink}; outline: none; }
.lt-editor h1, .lt-editor h2, .lt-editor h3 { font-size: 16px; font-weight: 700; margin: 10px 0 4px; color: ${BRAND.navy}; }
.lt-editor h1 { font-size: 1.45em; } .lt-editor h2 { font-size: 1.2em; }
.lt-editor p { margin: 0 0 6px; text-align: justify; }
.lt-editor ol { margin: 0 0 6px; padding-inline-start: 28px; list-style: decimal; }
.lt-editor li { margin-bottom: 3px; }
.lt-editor li p { margin: 0; text-align: justify !important; }
${letterBodyCss({ navy: BRAND.navy, gold: BRAND.gold, navyLight: BRAND.navyLight, inkMuted: BRAND.inkMuted }).replace(/\n(?=[.a-z])/g, '\n.lt-editor ')}
.lt-editor table.lt-tbl td, .lt-editor table.lt-tbl th { white-space: normal; position: relative; min-width: 3em; }
.lt-editor table.lt-tbl td p, .lt-editor table.lt-tbl th p { margin: 0; text-align: inherit !important; }
.lt-editor table.lt-tbl tbody tr > td { background: ${BRAND.white}; }
.lt-editor table.lt-tbl:has(tr:first-child > th) tbody tr:nth-child(odd):not(:first-child) > td,
.lt-editor table.lt-tbl:not(:has(tr:first-child > th)) tbody tr:nth-child(even) > td { background: ${BRAND.navyLight}; }
.lt-editor .selectedCell::after { content: ''; position: absolute; inset: 0; background: ${BRAND.gold}; opacity: 0.25; pointer-events: none; }
.lt-editor .lt-pb-editor { margin: 10px 0; border-top: 2px dashed ${BRAND.inkMuted}; text-align: center; font: 700 11px Tajawal, sans-serif; color: ${BRAND.inkMuted}; line-height: 0; user-select: none; }
.lt-editor .lt-pb-editor::first-line { background: ${BRAND.white}; }
.lt-editor .ProseMirror-selectednode.lt-pb-editor, .lt-editor hr.ProseMirror-selectednode { outline: 2px solid ${BRAND.gold}; }
.lt-editor .ProseMirror-gapcursor::after { border-top-color: ${BRAND.navy}; }
.lt-editor .lt-find { background: ${BRAND.goldLight}; }
${letterFontFaceCss(Object.keys(LETTER_FONTS) as LetterFontKey[], (file) => `/fonts/letter/${file}`)}
`;

const COLOR_NAMES: Record<keyof typeof LETTER_COLORS, string> = { navy: 'كحلي', gold: 'ذهبي داكن', goldBright: 'ذهبي', ink: 'أسود الكتاب', muted: 'رمادي' };
const HL_NAMES: Record<keyof typeof LETTER_HIGHLIGHTS, string> = { goldSoft: 'ذهبي ناعم', goldLight: 'ذهبي فاتح', navyLight: 'كحلي فاتح' };
const BG_NAMES: Record<keyof typeof LETTER_CELL_BG, string> = { gold: 'ذهبي', goldSoft: 'ذهبي ناعم', navyLight: 'كحلي فاتح', white: 'أبيض' };
const SYMBOLS = ['ﷺ', 'ﷻ', '﴿', '﴾', '«', '»', '—', '…', '٪', '×', '÷', '✓', '•', '№', '°', '؛', '،', '؟'];

type Props = { value: LetterBlock[]; onChange: (v: LetterBlock[]) => void; letterId: string | null; label: string; hint: string; minutes: boolean };

export function BodyEditor({ value, onChange, letterId, label, hint, minutes }: Props) {
  const [images, setImages] = useState<LetterImage[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [uploading, setUploading] = useState(false);
  const [full, setFull] = useState(false);
  const [finding, setFinding] = useState(false);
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

  // ملء الشاشة: Esc يخرج، وصفحة الخلفية لا تتمرر
  useEffect(() => {
    if (!full) return;
    const esc = (e: KeyboardEvent) => e.key === 'Escape' && setFull(false);
    document.addEventListener('keydown', esc);
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.removeEventListener('keydown', esc);
      document.body.style.overflow = prev;
    };
  }, [full]);

  // Ctrl+F يفتح البحث داخل المحرّر بدل بحث المتصفح
  useEffect(() => {
    const dom = editor?.view.dom;
    if (!dom) return;
    const key = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && (e.key === 'f' || e.key === 'h')) {
        e.preventDefault();
        setFinding(true);
      }
    };
    dom.addEventListener('keydown', key);
    return () => dom.removeEventListener('keydown', key);
  }, [editor]);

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
  const words = useMemo(() => countWords(value), [value]);

  return (
    <div className={full ? 'fixed inset-0 z-50 flex flex-col gap-2 bg-paper p-2 sm:p-4' : 'space-y-2'} role={full ? 'dialog' : undefined} aria-modal={full || undefined} aria-label={full ? label : undefined}>
      <style>{EDITOR_CSS}</style>
      <label htmlFor="lt-b" className="block text-sm font-bold text-navy" onClick={() => editor?.commands.focus()}>
        {label}
      </label>
      <div className={`overflow-hidden rounded-xl border border-line bg-navy-50 focus-within:border-gold ${full ? 'flex min-h-0 flex-1 flex-col' : ''}`}>
        {editor ? (
          <Toolbar editor={editor} full={full} setFull={setFull} finding={finding} setFinding={setFinding}>
            {letterId ? (
              <label className={`${toolCls} cursor-pointer gap-1.5 px-2 ${imagesFull || uploading ? 'pointer-events-none opacity-40' : ''}`} title={imagesFull ? `الحد ${LETTER_LIMITS.images} صورة` : 'إدراج صورة عند المؤشر (JPG أو PNG أو WebP)'}>
                {EdIcon.image}
                <span className="text-xs font-bold">{uploading ? 'جارٍ الرفع…' : 'صورة'}</span>
                <input type="file" accept="image/jpeg,image/png,image/webp" className="hidden" disabled={imagesFull || uploading} onChange={(e) => { void upload(e.target.files?.[0]); e.target.value = ''; }} />
              </label>
            ) : (
              <span className={`${toolCls} cursor-not-allowed gap-1.5 px-2 opacity-40`} title="احفظ المسودة أولاً لإدراج الصور">
                {EdIcon.image}
                <span className="text-xs font-bold">صورة</span>
              </span>
            )}
            <ImportFromFile letterId={letterId} imagesCount={images.length} bodyBlocks={value.length} className={`${toolCls} cursor-pointer px-2 text-xs font-bold`} onInsert={imported} />
          </Toolbar>
        ) : (
          <div className="h-24 border-b border-line bg-white" />
        )}
        <ImagesCtx.Provider value={api}>
          {/* الورقة: بعرض المنطقة الآمنة في A4 تقريباً، فما يراه الكاتب قريب مما يُطبع */}
          <div className={`overflow-auto px-2 py-4 sm:px-4 ${full ? 'min-h-0 flex-1' : 'max-h-[75vh]'}`} onClick={(e) => e.target === e.currentTarget && editor?.commands.focus('end')}>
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
          <span>{words} كلمة</span>
          <span className={value.length > LETTER_LIMITS.blocks ? 'font-bold text-bad-fg' : ''}>
            {value.length} من {LETTER_LIMITS.blocks} فقرة{value.length > LETTER_LIMITS.blocks ? ' — تجاوزت الحد' : ''}
          </span>
          <span>
            الصور: {images.length} من {LETTER_LIMITS.images}
          </span>
        </div>
      </div>
      {full ? null : <p className="text-xs text-ink-muted">{hint}</p>}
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

/** عدد الكلمات في النص (الفقرات والبنود والعناوين وخلايا الجداول) */
function countWords(blocks: LetterBlock[]): number {
  const texts = blocks.flatMap((b) => (b.t === 'tbl' ? b.rows.flat() : 'x' in b ? [b.x] : []));
  return texts.join(' ').replace(/\*\*|__/g, ' ').split(/\s+/).filter((w) => /[\p{L}\p{N}]/u.test(w)).length;
}

const toolCls = 'inline-flex h-9 min-w-9 items-center justify-center rounded-lg text-navy transition hover:bg-navy-50 disabled:pointer-events-none disabled:opacity-40';
const selectCls = 'h-9 rounded-lg border border-line bg-white px-1.5 text-sm font-bold text-navy focus:border-gold focus:outline-none disabled:opacity-40';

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

/** قائمة منسدلة صغيرة تُغلق بالنقر خارجها */
function Drop({ title, icon, disabled, active, children, wide }: { title: string; icon: ReactNode; disabled?: boolean; active?: boolean; children: (close: () => void) => ReactNode; wide?: boolean }) {
  // القائمة ثابتة الموضع تحت زرها: شريط الأدوات يتمرر (overflow) فكانت القائمة الطويلة تُقصّ داخله
  const [pos, setPos] = useState<{ top: number; right?: number; left?: number } | null>(null);
  const box = useRef<HTMLDivElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const open = pos !== null;
  const place = () => {
    const r = box.current!.getBoundingClientRect();
    setPos({ top: r.bottom + 4, right: Math.max(8, window.innerWidth - r.right) });
  };
  const toggle = () => (open ? setPos(null) : place());
  // لا تخرج القائمة من النافذة يساراً (اتجاه RTL)
  useLayoutEffect(() => {
    if (!pos || pos.left !== undefined || !panel.current) return;
    if (panel.current.getBoundingClientRect().left < 8) setPos({ top: pos.top, left: 8 });
  }, [pos]);
  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => !box.current?.contains(e.target as globalThis.Node) && !panel.current?.contains(e.target as globalThis.Node) && setPos(null);
    // التمرير وتغيّر حجم النافذة يُعيدان القائمة تحت زرها (لا يغلقانها: الإغلاق أثناء النقر يضيّع اختيار اللون)
    const follow = (e: Event) => !panel.current?.contains(e.target as globalThis.Node) && place();
    document.addEventListener('mousedown', close);
    window.addEventListener('scroll', follow, true);
    window.addEventListener('resize', follow);
    return () => {
      document.removeEventListener('mousedown', close);
      window.removeEventListener('scroll', follow, true);
      window.removeEventListener('resize', follow);
    };
  }, [open]);
  return (
    <div ref={box} className="relative">
      <Tool title={title} disabled={disabled} active={open || active} on={toggle} wide={wide}>
        {icon}
      </Tool>
      {pos ? (
        <div
          ref={panel}
          className="fixed z-50 max-h-[70vh] min-w-max overflow-auto rounded-xl border border-line bg-white p-2 shadow-lg"
          style={{ top: pos.top, right: pos.right, left: pos.left }}
          role="dialog"
          aria-label={title}
          onMouseDown={(e) => e.target instanceof HTMLButtonElement && e.preventDefault()}
        >
          {children(() => setPos(null))}
        </div>
      ) : null}
    </div>
  );
}

/** مفتاح الخط من اسمه في المحرّر ('' للرسمي) */
function fontKeyOf(v: unknown): LetterFontKey | '' {
  if (typeof v !== 'string') return '';
  const first = v.split(',')[0]!.replace(/["']/g, '').trim().toLowerCase();
  return (Object.keys(LETTER_FONTS) as LetterFontKey[]).find((k) => LETTER_FONTS[k].family.toLowerCase() === first) ?? '';
}

const same = (a: string | null, b: string) => !!a && a.toLowerCase() === b.toLowerCase();

/**
 * لوحة الألوان (D217): ألوان الهوية أولاً بأسمائها، ثم ألوان قياسية، ثم «لون مخصص» بأي لون، و«بلا» يزيل اللون.
 * اللون يُطبَّق بـ#rrggbb وحده.
 */
function ColorPicker<K extends string>({
  brand,
  brandNames,
  standard,
  current,
  fallback,
  onPick,
  noneLabel,
}: {
  brand: Record<K, string>;
  brandNames: Record<K, string>;
  standard: readonly string[];
  current: string | null;
  fallback: string;
  onPick: (hex: string | null) => void;
  noneLabel: string;
}) {
  const [custom, setCustom] = useState(current && /^#[0-9a-f]{6}$/i.test(current) ? current : fallback);
  const sw = (hex: string, name: string) => (
    <button
      key={hex + name}
      type="button"
      title={name}
      aria-label={name}
      aria-pressed={same(current, hex)}
      onClick={() => onPick(hex)}
      className={`h-6 w-6 rounded-md border ${same(current, hex) ? 'ring-2 ring-gold ring-offset-1' : 'border-line'}`}
      style={{ background: hex }}
    />
  );
  return (
    <div className="flex w-60 flex-col gap-2">
      <p className="text-[11px] font-bold text-gold-700">ألوان الأكاديمية</p>
      <div className="flex flex-wrap gap-1.5">{(Object.keys(brand) as K[]).map((k) => sw(brand[k], brandNames[k]))}</div>
      <p className="text-[11px] font-bold text-gold-700">ألوان قياسية</p>
      <div className="grid grid-cols-7 gap-1.5">{standard.map((hex) => sw(hex, hex))}</div>
      <div className="flex items-center gap-2 border-t border-line pt-2">
        <label className="flex items-center gap-1.5 text-xs font-bold text-navy">
          <input type="color" aria-label="لون مخصص" value={custom} onChange={(e) => setCustom(e.target.value)} className="h-7 w-9 cursor-pointer rounded border border-line bg-white p-0.5" />
          لون مخصص
        </label>
        <button type="button" onClick={() => onPick(custom.toLowerCase())} className="ms-auto rounded-lg border border-line px-2 py-1 text-xs font-bold text-navy hover:bg-navy-50">
          تطبيق
        </button>
      </div>
      <button type="button" onClick={() => onPick(null)} className="rounded-lg px-2 py-1 text-xs font-bold text-navy hover:bg-navy-50">
        {noneLabel}
      </button>
    </div>
  );
}

/** لوحة ألوان من قائمة ثابتة، و«بلا» يزيل اللون */
function Swatches<K extends string>({ colors, names, current, onPick, noneLabel }: { colors: Record<K, string>; names: Record<K, string>; current: string | null; onPick: (hex: string | null, key: K | null) => void; noneLabel: string }) {
  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex gap-1.5">
        {(Object.keys(colors) as K[]).map((k) => (
          <button
            key={k}
            type="button"
            title={names[k]}
            aria-label={names[k]}
            aria-pressed={current?.toLowerCase() === colors[k].toLowerCase()}
            onClick={() => onPick(colors[k], k)}
            className={`h-7 w-7 rounded-md border ${current?.toLowerCase() === colors[k].toLowerCase() ? 'ring-2 ring-gold ring-offset-1' : 'border-line'}`}
            style={{ background: colors[k] }}
          />
        ))}
      </div>
      <button type="button" onClick={() => onPick(null, null)} className="rounded-lg px-2 py-1 text-xs font-bold text-navy hover:bg-navy-50">
        {noneLabel}
      </button>
    </div>
  );
}

function Toolbar({ editor, children, full, setFull, finding, setFinding }: { editor: Editor; children: ReactNode; full: boolean; setFull: (v: boolean) => void; finding: boolean; setFinding: (v: boolean) => void }) {
  const s = useEditorState({
    editor,
    selector: ({ editor: e }) => {
      const ts = e.getAttributes('textStyle');
      const block = e.isActive('heading') ? e.getAttributes('heading') : e.getAttributes('paragraph');
      const cell = e.isActive('tableHeader') ? e.getAttributes('tableHeader') : e.getAttributes('tableCell');
      return {
        bold: e.isActive('bold'),
        italic: e.isActive('italic'),
        underline: e.isActive('underline'),
        strike: e.isActive('strike'),
        align: (['center', 'right', 'left', 'justify'] as const).find((a) => e.isActive({ textAlign: a })) ?? null,
        level: e.isActive('heading') ? Number(e.getAttributes('heading').level) || 3 : 0,
        ol: e.isActive('orderedList'),
        ul: e.isActive('bulletList'),
        table: e.isActive('table'),
        image: e.isActive('letterImage'),
        size: typeof ts.fontSize === 'string' ? String(Math.round(parseFloat(ts.fontSize))) : '',
        font: fontKeyOf(ts.fontFamily),
        color: (ts.color as string | undefined) ?? null,
        bg: (ts.backgroundColor as string | undefined) ?? null,
        lh: block.lineHeight ? String(block.lineHeight) : '',
        indent: Number(block.indent) || 0,
        cellAlign: (cell.align as string | null) ?? null,
        cellBg: cell.bg ? LETTER_CELL_BG[cell.bg as keyof typeof LETTER_CELL_BG] ?? null : null,
        header: e.isActive('tableHeader'),
        canMerge: e.can().mergeCells(),
        canSplit: e.can().splitCell(),
        undo: e.can().undo(),
        redo: e.can().redo(),
        ...tableSize(e),
      };
    },
  });
  const c = () => editor.chain().focus();
  const inList = s.ol || s.ul;
  const painter = useFormatPainter(editor);
  return (
    <div className="sticky top-0 z-10 max-h-[70vh] overflow-auto border-b border-line bg-white">
      {/* الصف الأول: النص */}
      <div className="flex flex-wrap items-center gap-0.5 px-2 pt-1.5" role="toolbar" aria-label="تنسيق النص">
        <Tool title="تراجع (Ctrl+Z)" disabled={!s.undo} on={() => c().undo().run()}>{EdIcon.undo}</Tool>
        <Tool title="إعادة (Ctrl+Y)" disabled={!s.redo} on={() => c().redo().run()}>{EdIcon.redo}</Tool>
        <Sep />
        <select
          aria-label="نمط الفقرة"
          title="نمط الفقرة"
          value={s.level ? `h${s.level}` : 'p'}
          disabled={s.table || s.image || inList}
          onChange={(e) => {
            const v = e.target.value;
            if (v === 'p') c().setParagraph().run();
            else c().setHeading({ level: Number(v.slice(1)) as 1 | 2 | 3 }).run();
          }}
          className={`${selectCls} w-32`}
        >
          <option value="p">فقرة</option>
          <option value="h1">عنوان رئيسي</option>
          <option value="h2">عنوان فرعي</option>
          <option value="h3">عنوان قسم</option>
        </select>
        <select
          aria-label="الخط"
          title="الخط"
          value={s.font}
          disabled={s.image}
          onChange={(e) => {
            const k = e.target.value as LetterFontKey | '';
            if (k) c().setFontFamily(LETTER_FONTS[k].family).run();
            else c().unsetFontFamily().run();
          }}
          className={`${selectCls} w-36`}
          style={s.font ? { fontFamily: `'${LETTER_FONTS[s.font].family}'` } : undefined}
        >
          <option value="" style={{ fontFamily: "'Times New Roman', Amiri, serif" }}>
            الخط الرسمي
          </option>
          {(Object.keys(LETTER_FONTS) as LetterFontKey[]).map((k) => (
            <option key={k} value={k} style={{ fontFamily: `'${LETTER_FONTS[k].family}'` }}>
              {LETTER_FONTS[k].label}
            </option>
          ))}
        </select>
        <select
          aria-label="حجم الخط"
          title={s.table ? 'خط الجدول يُضبط تلقائياً ليتسع لعرض الصفحة' : 'حجم الخط (بالنقطة)'}
          value={s.size}
          disabled={s.table || s.image}
          onChange={(e) => (e.target.value ? c().setFontSize(`${e.target.value}pt`).run() : c().unsetFontSize().run())}
          className={`${selectCls} w-20`}
        >
          <option value="">الحجم</option>
          {LETTER_SIZES.map((z) => (
            <option key={z} value={String(z)}>
              {z}
            </option>
          ))}
        </select>
        <Sep />
        <Tool title="عريض (Ctrl+B)" active={s.bold} on={() => c().toggleBold().run()}>{EdIcon.bold}</Tool>
        <Tool title="مائل (Ctrl+I)" active={s.italic} on={() => c().toggleItalic().run()}>{EdIcon.italic}</Tool>
        <Tool title="تسطير (Ctrl+U)" active={s.underline} on={() => c().toggleUnderline().run()}>{EdIcon.underline}</Tool>
        <Tool title="شطب (Ctrl+Shift+S)" active={s.strike} on={() => c().toggleStrike().run()}>{EdIcon.strike}</Tool>
        <Drop title="لون النص" active={!!s.color} icon={<span className="relative">{EdIcon.color}<span className="absolute inset-x-0.5 -bottom-0.5 h-1 rounded" style={{ background: s.color ?? BRAND.ink }} /></span>}>
          {(close) => (
            <ColorPicker
              brand={LETTER_COLORS}
              brandNames={COLOR_NAMES}
              standard={LETTER_STANDARD_TEXT_COLORS}
              current={s.color}
              fallback={BRAND.ink}
              noneLabel="اللون التلقائي"
              onPick={(hex) => {
                if (hex) c().setColor(hex).run();
                else c().unsetColor().run();
                close();
              }}
            />
          )}
        </Drop>
        <Drop title="تظليل النص" active={!!s.bg} icon={<span className="relative">{EdIcon.highlight}<span className="absolute inset-x-0.5 -bottom-0.5 h-1 rounded" style={{ background: s.bg ?? BRAND.goldSoft }} /></span>}>
          {(close) => (
            <ColorPicker
              brand={LETTER_HIGHLIGHTS}
              brandNames={HL_NAMES}
              standard={LETTER_STANDARD_HIGHLIGHTS}
              current={s.bg}
              fallback={BRAND.goldSoft}
              noneLabel="بلا تظليل"
              onPick={(hex) => {
                if (hex) c().setBackgroundColor(hex).run();
                else c().unsetBackgroundColor().run();
                close();
              }}
            />
          )}
        </Drop>
        <Tool title="مسح التنسيق" on={() => c().unsetAllMarks().unsetTextAlign().setBlockLineHeight(null).run()}>{EdIcon.clear}</Tool>
        <Tool title={painter.active ? 'نسخ التنسيق: حدّد النص الذي تريد تنسيقه (Esc للإلغاء)' : 'نسخ التنسيق: انسخ تنسيق موضع المؤشر ثم حدّد نصاً آخر'} active={painter.active} on={painter.toggle}>
          {EdIcon.painter}
        </Tool>
      </div>
      {/* الصف الثاني: الفقرة والإدراج */}
      <div className="flex flex-wrap items-center gap-0.5 px-2 pb-1.5" role="toolbar" aria-label="الفقرة والإدراج">
        <Tool title="محاذاة لليمين (Ctrl+R)" active={s.align === 'right'} disabled={s.table || inList} on={() => (s.align === 'right' ? c().unsetTextAlign().run() : c().setTextAlign('right').run())}>{EdIcon.alignRight}</Tool>
        <Tool title="توسيط (Ctrl+E)" active={s.align === 'center'} disabled={s.table || inList} on={() => (s.align === 'center' ? c().unsetTextAlign().run() : c().setTextAlign('center').run())}>{EdIcon.center}</Tool>
        <Tool title="محاذاة لليسار (Ctrl+L)" active={s.align === 'left'} disabled={s.table || inList} on={() => (s.align === 'left' ? c().unsetTextAlign().run() : c().setTextAlign('left').run())}>{EdIcon.alignLeft}</Tool>
        <Tool title="ضبط الطرفين (Ctrl+J)" active={s.align === 'justify'} disabled={s.table || inList} on={() => (s.align === 'justify' ? c().unsetTextAlign().run() : c().setTextAlign('justify').run())}>{EdIcon.justify}</Tool>
        <Sep />
        <Tool title="قائمة مرقّمة" active={s.ol} disabled={s.table} on={() => c().toggleOrderedList().run()}>{EdIcon.olist}</Tool>
        <Tool title="قائمة نقطية" active={s.ul} disabled={s.table} on={() => c().toggleBulletList().run()}>{EdIcon.ulist}</Tool>
        <Tool
          title={inList ? 'إنقاص مستوى البند (Shift+Tab)' : 'إنقاص الإزاحة (Shift+Tab)'}
          disabled={s.table || (!inList && s.indent === 0)}
          on={() => (inList ? c().liftListItem('listItem').run() : c().outdent().run())}
        >
          {EdIcon.outdent}
        </Tool>
        <Tool title={inList ? 'بند فرعي (Tab)' : 'زيادة الإزاحة (Tab)'} disabled={s.table} on={() => (inList ? c().sinkListItem('listItem').run() : c().indent().run())}>
          {EdIcon.indent}
        </Tool>
        <select
          aria-label="تباعد الأسطر"
          title="تباعد الأسطر"
          value={s.lh}
          disabled={s.table || s.image}
          onChange={(e) => c().setBlockLineHeight(e.target.value ? Number(e.target.value) : null).run()}
          className={`${selectCls} w-24`}
        >
          <option value="">التباعد</option>
          {LETTER_LINE_HEIGHTS.map((h) => (
            <option key={h} value={String(h)}>
              {h === 1 ? 'مفرد' : h === 2 ? 'مزدوج' : h}
            </option>
          ))}
        </select>
        <Sep />
        <TablePicker disabled={s.table} onPick={(rows, cols) => c().insertTable({ rows, cols, withHeaderRow: true }).run()} />
        {children}
        <Tool title="خط فاصل" disabled={s.table} on={() => c().setHorizontalRule().run()}>{EdIcon.hr}</Tool>
        <Tool title="فاصل صفحة: ما بعده يبدأ في صفحة جديدة" disabled={s.table} on={() => c().insertContent({ type: 'pageBreak' }).run()}>{EdIcon.pageBreak}</Tool>
        <Drop title="إدراج رمز" icon={EdIcon.symbol}>
          {(close) => (
            <div className="grid grid-cols-6 gap-1" style={{ fontFamily: "'Times New Roman', Amiri, serif" }}>
              {SYMBOLS.map((ch) => (
                <button
                  key={ch}
                  type="button"
                  aria-label={`إدراج ${ch}`}
                  onClick={() => {
                    c().insertContent(ch).run();
                    close();
                  }}
                  className="h-9 w-9 rounded-lg border border-line text-lg text-navy hover:bg-navy-50"
                >
                  {ch}
                </button>
              ))}
            </div>
          )}
        </Drop>
        <Sep />
        <Tool title="بحث واستبدال (Ctrl+F)" active={finding} on={() => setFinding(!finding)}>{EdIcon.search}</Tool>
        <Tool title={full ? 'إنهاء ملء الشاشة (Esc)' : 'ملء الشاشة'} active={full} on={() => setFull(!full)}>{full ? EdIcon.collapse : EdIcon.expand}</Tool>
      </div>
      {finding ? <FindBar editor={editor} onClose={() => setFinding(false)} /> : null}
      {/* صف الجدول ثابت الارتفاع دائماً (كشريط Word السياقي): ظهوره عند دخول الجدول كان يزيح النص أثناء السحب فلا تُحدَّد الخلايا */}
      {!s.table ? (
        <div className="flex h-[42px] items-center overflow-hidden whitespace-nowrap border-t border-line bg-paper px-3 text-xs text-ink-muted" aria-hidden="true">
          أدوات الجدول (الدمج، والتقسيم، وصف الرأس، والمحاذاة، والتظليل) تظهر هنا حين يكون المؤشر داخل جدول.
        </div>
      ) : null}
      {s.table ? (
        <div className="flex h-[42px] flex-nowrap items-center gap-1 overflow-x-auto whitespace-nowrap border-t border-line bg-gold-soft px-2" role="toolbar" aria-label="أدوات الجدول">
          <span className="px-1 text-xs font-bold text-gold-700">الجدول ({s.rows} × {s.cols}) :</span>
          <Tool wide title="صف فوق" disabled={s.rows >= LETTER_LIMITS.rows} on={() => c().addRowBefore().run()}>+ صف فوق</Tool>
          <Tool wide title="صف تحت" disabled={s.rows >= LETTER_LIMITS.rows} on={() => c().addRowAfter().run()}>+ صف تحت</Tool>
          <Tool wide title="عمود يمين" disabled={s.cols >= LETTER_LIMITS.cols} on={() => c().addColumnBefore().run()}>+ عمود يمين</Tool>
          <Tool wide title="عمود يسار" disabled={s.cols >= LETTER_LIMITS.cols} on={() => c().addColumnAfter().run()}>+ عمود يسار</Tool>
          <Sep />
          <Tool wide title="دمج الخلايا المحددة (حدّدها بالسحب)" disabled={!s.canMerge} on={() => c().mergeCells().run()}>
            {EdIcon.merge}
            <span>دمج</span>
          </Tool>
          <Tool wide title="تقسيم الخلية المدموجة" disabled={!s.canSplit} on={() => c().splitCell().run()}>
            {EdIcon.split}
            <span>تقسيم</span>
          </Tool>
          <Tool wide title="صف رأس ذهبي في أعلى الجدول" active={s.header} on={() => c().toggleHeaderRow().run()}>صف الرأس</Tool>
          <Sep />
          <Tool title="محاذاة الخلية لليمين" active={s.cellAlign === 'right'} on={() => c().setCellAttribute('align', s.cellAlign === 'right' ? null : 'right').run()}>{EdIcon.alignRight}</Tool>
          <Tool title="توسيط الخلية" active={s.cellAlign === 'center'} on={() => c().setCellAttribute('align', s.cellAlign === 'center' ? null : 'center').run()}>{EdIcon.center}</Tool>
          <Tool title="محاذاة الخلية لليسار" active={s.cellAlign === 'left'} on={() => c().setCellAttribute('align', s.cellAlign === 'left' ? null : 'left').run()}>{EdIcon.alignLeft}</Tool>
          <Drop wide title="تظليل الخلية" active={!!s.cellBg} icon={<><span className="h-4 w-4 rounded border border-line" style={{ background: s.cellBg ?? BRAND.white }} /><span>تظليل</span></>}>
            {(close) => (
              <Swatches
                colors={LETTER_CELL_BG}
                names={BG_NAMES}
                current={s.cellBg}
                noneLabel="التظليل التلقائي"
                onPick={(_hex, key) => {
                  c().setCellAttribute('bg', key).run();
                  close();
                }}
              />
            )}
          </Drop>
          <Sep />
          <Tool wide title="حذف الصف" on={() => c().deleteRow().run()}>− الصف</Tool>
          <Tool wide title="حذف العمود" on={() => c().deleteColumn().run()}>− العمود</Tool>
          <Tool wide title="حذف الجدول" on={() => c().deleteTable().run()}>
            {EdIcon.trash}
            <span>الجدول</span>
          </Tool>
        </div>
      ) : null}
    </div>
  );
}

/** نسخ التنسيق: يحفظ علامات موضع المؤشر، ثم يطبّقها على أول نص يُحدَّد بعده */
function useFormatPainter(editor: Editor) {
  const [marks, setMarks] = useState<readonly PMMark[] | null>(null);
  useEffect(() => {
    if (!marks) return;
    const apply = () => {
      const { state, view } = editor;
      const { from, to, empty } = state.selection;
      if (empty) return;
      const tr = state.tr;
      for (const type of Object.values(state.schema.marks)) tr.removeMark(from, to, type);
      for (const m of marks) tr.addMark(from, to, m);
      view.dispatch(tr);
      setMarks(null);
    };
    const esc = (e: KeyboardEvent) => e.key === 'Escape' && setMarks(null);
    const dom = editor.view.dom;
    dom.addEventListener('mouseup', apply);
    dom.addEventListener('keyup', apply);
    document.addEventListener('keydown', esc);
    dom.style.cursor = 'copy';
    return () => {
      dom.removeEventListener('mouseup', apply);
      dom.removeEventListener('keyup', apply);
      document.removeEventListener('keydown', esc);
      dom.style.cursor = '';
    };
  }, [marks, editor]);
  return {
    active: !!marks,
    toggle: () => {
      if (marks) return setMarks(null);
      const st = editor.state;
      setMarks(st.storedMarks ?? st.selection.$from.marks());
    },
  };
}

/** مواضع النص المطابق في المستند (داخل كل كتلة نصية، عبر التنسيقات) */
function findMatches(editor: Editor, q: string): { from: number; to: number }[] {
  if (!q) return [];
  const out: { from: number; to: number }[] = [];
  editor.state.doc.descendants((node, pos) => {
    if (!node.isTextblock) return true;
    const text = node.textContent;
    for (let i = text.indexOf(q); i >= 0; i = text.indexOf(q, i + q.length)) out.push({ from: pos + 1 + i, to: pos + 1 + i + q.length });
    return false;
  });
  return out;
}

function FindBar({ editor, onClose }: { editor: Editor; onClose: () => void }) {
  const [q, setQ] = useState('');
  const [rep, setRep] = useState('');
  const [msg, setMsg] = useState('');
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => input.current?.focus(), []);
  const matches = findMatches(editor, q);
  const next = () => {
    const all = findMatches(editor, q);
    if (!all.length) return setMsg('لا نتائج');
    const after = editor.state.selection.to;
    const m = all.find((x) => x.from >= after) ?? all[0]!;
    editor.chain().setTextSelection(m).scrollIntoView().run();
    setMsg(`${all.indexOf(m) + 1} من ${all.length}`);
  };
  const replaceOne = () => {
    const { from, to } = editor.state.selection;
    if (q && editor.state.doc.textBetween(from, to) === q) {
      editor.view.dispatch(editor.state.tr.insertText(rep, from, to));
    }
    next();
  };
  const replaceAll = () => {
    const all = findMatches(editor, q);
    if (!all.length) return setMsg('لا نتائج');
    const tr = editor.state.tr;
    // من الآخر إلى الأول فلا تنزاح المواضع
    for (const m of [...all].reverse()) tr.insertText(rep, m.from, m.to);
    editor.view.dispatch(tr);
    setMsg(`استُبدل ${all.length}`);
  };
  const field = 'h-8 w-40 rounded-lg border border-line bg-white px-2 text-sm text-navy focus:border-gold focus:outline-none';
  return (
    <div className="flex flex-wrap items-center gap-1.5 border-t border-line bg-navy-50 px-2 py-1.5" role="search" aria-label="بحث واستبدال">
      <input
        ref={input}
        aria-label="ابحث عن"
        placeholder="ابحث عن…"
        value={q}
        onChange={(e) => {
          setQ(e.target.value);
          setMsg('');
        }}
        onKeyDown={(e) => {
          if (e.key === 'Enter') {
            e.preventDefault();
            next();
          } else if (e.key === 'Escape') onClose();
        }}
        className={field}
      />
      <input aria-label="استبدل بـ" placeholder="استبدل بـ…" value={rep} onChange={(e) => setRep(e.target.value)} onKeyDown={(e) => e.key === 'Escape' && onClose()} className={field} />
      <button type="button" className={btnGhost} disabled={!q} onClick={next}>
        التالي
      </button>
      <button type="button" className={btnGhost} disabled={!q} onClick={replaceOne}>
        استبدال
      </button>
      <button type="button" className={btnGhost} disabled={!q} onClick={replaceAll}>
        استبدال الكل
      </button>
      <span className="text-xs text-ink-muted" aria-live="polite">
        {msg || (q ? `${matches.length} نتيجة` : '')}
      </span>
      <button type="button" className="ms-auto rounded-lg px-2 text-lg text-ink-muted hover:bg-white" aria-label="إغلاق البحث" onClick={onClose}>
        ×
      </button>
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
  const [hover, setHover] = useState<[number, number]>([2, 3]);
  const R = 8;
  const C = 8;
  return (
    <Drop title="إدراج جدول" disabled={disabled} icon={EdIcon.table}>
      {(close) => (
        <div>
          <div className="grid gap-0.5" style={{ gridTemplateColumns: `repeat(${C}, 1.25rem)` }}>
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
                    close();
                  }}
                  className={`h-5 w-5 rounded-sm border ${on ? (r === 1 ? 'border-gold bg-gold' : 'border-gold bg-gold-soft') : 'border-line bg-white'}`}
                />
              );
            })}
          </div>
          <p className="mt-1.5 text-center text-xs font-bold text-navy">
            {hover[0]} صف × {hover[1]} عمود
          </p>
          <p className="text-center text-[11px] text-ink-muted">أول صف رأس ذهبي، ويمكن إلغاؤه وإضافة صفوف وأعمدة ودمج الخلايا بعد الإدراج</p>
        </div>
      )}
    </Drop>
  );
}
