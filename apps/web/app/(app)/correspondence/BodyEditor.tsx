'use client';

// محرّر نص الكتاب والتعميم والمحضر (D143، spec/56): أزرار تنسيق فوق الصندوق النصي نفسه، ومعاينة حيّة بالشكل المطبوع،
// وصور داخل النص (20 على الأكثر، spec/85) تُرفع للمسودة المحفوظة وتوضع في مكان المؤشر. الأزرار تضع علامات صغيرة في النص
// (**عريض** و__تسطير__ و«>> » للتوسيط…) فيبقى الصندوق كما يعرفه الكاتب، والكتب القديمة كما هي.
import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { btnGhost, inputCls, Notice } from '@/components/ui';
import { BRAND } from '@/lib/brand';
import { rpc } from '@/lib/client-api';
import { LETTER_LIMITS, LETTER_TABLE_FIT_JS, letterBodyCss, letterBodyHtml, parseLetterBody, type LetterImageSrc } from '@/lib/letters';
import { ImportFromFile, type UploadedImage } from './ImportFromFile';

interface LetterImage {
  id: string;
  n: number;
  file_name: string;
  width: 'full' | 'half';
  caption: string | null;
}

const PREVIEW_CSS = `
.lt-preview { font-family: 'Times New Roman', Amiri, serif; font-size: 15px; line-height: 1.7; color: ${BRAND.ink}; }
.lt-preview h3 { font-size: 16px; font-weight: 700; margin: 10px 0 4px; color: ${BRAND.navy}; }
.lt-preview p { margin: 0 0 6px; text-align: justify; }
.lt-preview ol { margin: 0 0 6px; padding-inline-start: 28px; list-style: decimal; }
.lt-preview li { margin-bottom: 3px; }
${letterBodyCss({ navy: BRAND.navy, gold: BRAND.gold, navyLight: BRAND.navyLight, inkMuted: BRAND.inkMuted }).replace(/\n(?=[.a-z])/g, '\n.lt-preview ')}
`;

export function BodyEditor({ value, onChange, letterId, label, hint, minutes }: { value: string; onChange: (v: string) => void; letterId: string | null; label: string; hint: string; minutes: boolean }) {
  const ref = useRef<HTMLTextAreaElement>(null);
  const [images, setImages] = useState<LetterImage[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [uploading, setUploading] = useState(false);

  useEffect(() => {
    if (!letterId) return;
    void rpc<LetterImage[]>('letter_images', { p_letter: letterId }).then((r) => r.ok && setImages(r.data ?? []));
  }, [letterId]);

  /** يحيط التحديد بعلامتين (أو يضعهما حول نص مثال إن لم يُحدَّد شيء) */
  function wrap(mark: string, sample: string) {
    const t = ref.current;
    if (!t) return;
    const { selectionStart: a, selectionEnd: b } = t;
    const sel = value.slice(a, b) || sample;
    const next = value.slice(0, a) + mark + sel + mark + value.slice(b);
    onChange(next);
    requestAnimationFrame(() => {
      t.focus();
      t.setSelectionRange(a + mark.length, a + mark.length + sel.length);
    });
  }

  /** يضع بادئة في أول كل سطر من الأسطر المحددة (ويزيل البادئات الأخرى منه) */
  function prefix(p: string) {
    const t = ref.current;
    if (!t) return;
    const a = value.lastIndexOf('\n', t.selectionStart - 1) + 1;
    let b = value.indexOf('\n', t.selectionEnd);
    if (b < 0) b = value.length;
    const lines = value
      .slice(a, b)
      .split('\n')
      .map((l) => p + l.replace(/^(>> |## |- |• |[0-9]+\.\s)/, ''));
    onChange(value.slice(0, a) + lines.join('\n') + value.slice(b));
    requestAnimationFrame(() => t.focus());
  }

  /** يُدرج نصاً في سطر مستقل عند المؤشر */
  function insertLine(text: string) {
    const t = ref.current;
    const at = t ? t.selectionEnd : value.length;
    const before = value.slice(0, at);
    const after = value.slice(at);
    const add = `${before && !before.endsWith('\n') ? '\n' : ''}${text}${after && !after.startsWith('\n') ? '\n' : ''}`;
    onChange(before + add + after);
    requestAnimationFrame(() => t?.focus());
  }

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
      insertLine(`[صورة ${body.n}]`);
    } finally {
      setUploading(false);
    }
  }

  async function update(img: LetterImage, p: Partial<Pick<LetterImage, 'width' | 'caption'>>) {
    const next = { ...img, ...p };
    setImages((x) => x.map((i) => (i.id === img.id ? next : i)));
    const r = await rpc('set_letter_image', { p_image: img.id, p_width: next.width, p_caption: next.caption ?? '' });
    if (!r.ok) setErr(r.message);
  }

  async function remove(img: LetterImage) {
    if (!window.confirm(`حذف الصورة ${img.n}؟ يبقى سطرها في النص حتى تحذفه.`)) return;
    const res = await fetch(`/api/v1/letter-images/${img.id}`, { method: 'DELETE' });
    if (!res.ok) return setErr('تعذّر حذف الصورة');
    setImages((x) => x.filter((i) => i.id !== img.id));
  }

  /** محتوى ملف مستورد (spec/85): عند المؤشر أو بدل النص كله، وصوره المرفوعة تُضاف إلى البطاقات */
  function imported(text: string, mode: 'insert' | 'replace', added: UploadedImage[]) {
    if (added.length) setImages((x) => [...x, ...added].sort((p, q) => p.n - q.n));
    if (!text) return;
    if (mode === 'replace') onChange(text);
    else insertLine(text);
  }

  const srcs = new Map<number, LetterImageSrc>(images.map((i) => [i.n, { src: `/api/v1/letter-images/${i.id}`, width: i.width, caption: i.caption }]));
  const html = letterBodyHtml(parseLetterBody(value), srcs);
  // جداول المعاينة بالملاءمة نفسها التي في الـPDF (سطر واحد لكل خلية بأكبر خط يتسع لعرض المعاينة)
  const previewRef = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    if (previewRef.current) fitPreviewTables(previewRef.current);
  }, [html]);
  const tool = 'inline-flex h-9 min-w-9 items-center justify-center rounded-lg border border-line bg-white px-2.5 text-sm font-bold text-navy hover:bg-navy-50';

  return (
    <div className="space-y-2">
      <label htmlFor="lt-b" className="block text-sm font-bold text-navy">
        {label}
      </label>
      <div className="flex flex-wrap gap-1.5" role="toolbar" aria-label="تنسيق النص">
        <button type="button" className={tool} title="عريض: حدّد الكلمات ثم اضغط" onClick={() => wrap('**', 'نص عريض')}>
          <b>ع</b>&nbsp;عريض
        </button>
        <button type="button" className={tool} title="تسطير" onClick={() => wrap('__', 'نص مسطّر')}>
          <u>ت</u>&nbsp;تسطير
        </button>
        <button type="button" className={tool} title="يضع السطر في وسط الصفحة" onClick={() => prefix('>> ')}>
          توسيط
        </button>
        <button type="button" className={tool} onClick={() => prefix('## ')}>
          عنوان
        </button>
        <button type="button" className={tool} onClick={() => prefix('- ')}>
          بند مرقّم
        </button>
        <button type="button" className={tool} onClick={() => prefix('• ')}>
          بند نقطي
        </button>
        <button type="button" className={tool} title="أول سطر رأس الجدول، والخلايا يفصلها |" onClick={() => insertLine('| العمود الأول | العمود الثاني |\n| … | … |')}>
          جدول
        </button>
        {letterId ? (
          <label className={`${tool} cursor-pointer ${images.length >= LETTER_LIMITS.images || uploading ? 'pointer-events-none opacity-50' : ''}`}>
            {uploading ? 'جارٍ الرفع…' : 'إدراج صورة'}
            <input type="file" accept="image/jpeg,image/png,image/webp" className="hidden" disabled={images.length >= LETTER_LIMITS.images || uploading} onChange={(e) => void upload(e.target.files?.[0])} />
          </label>
        ) : (
          <span className="self-center text-xs text-ink-muted">احفظ المسودة أولاً لإدراج الصور</span>
        )}
        <ImportFromFile letterId={letterId} imagesCount={images.length} bodyBlocks={parseLetterBody(value).length} className={tool} onInsert={imported} />
      </div>
      <div className="grid gap-3 lg:grid-cols-2">
        <textarea
          id="lt-b"
          ref={ref}
          rows={minutes ? 8 : 14}
          value={value}
          onChange={(e) => onChange(e.target.value)}
          className={`${inputCls} ${minutes ? 'min-h-40' : 'min-h-72'} leading-relaxed`}
          style={{ fontFamily: "'Times New Roman', Amiri, serif", fontSize: '15px' }}
        />
        <div className="min-h-40 overflow-auto rounded-xl border border-line bg-white p-4" aria-label="معاينة النص">
          <style>{PREVIEW_CSS}</style>
          <p className="mb-2 text-xs font-bold text-gold-700">المعاينة كما سيُطبع</p>
          {/* النص مهرَّب في letterBodyHtml قبل التنسيق */}
          <div ref={previewRef} className="lt-preview" dangerouslySetInnerHTML={{ __html: html || '<p style="color:#5B6478">يظهر النص هنا…</p>' }} />
        </div>
      </div>
      <p className="text-xs text-ink-muted">{hint}</p>
      {images.length ? (
        <div className="grid gap-2">
          {images.map((img) => (
            <div key={img.id} className="flex items-center gap-2 rounded-xl border border-line bg-white p-2">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={`/api/v1/letter-images/${img.id}`} alt="" className="h-14 w-20 rounded-lg object-cover" />
              <div className="min-w-0 flex-1 space-y-1">
                <p className="text-xs font-bold text-navy">صورة {img.n}</p>
                <input
                  aria-label={`تعليق الصورة ${img.n}`}
                  placeholder="تعليق تحت الصورة (اختياري)"
                  defaultValue={img.caption ?? ''}
                  maxLength={200}
                  onBlur={(e) => e.target.value !== (img.caption ?? '') && void update(img, { caption: e.target.value })}
                  className={`${inputCls} h-8 text-xs`}
                />
              </div>
              <select aria-label={`عرض الصورة ${img.n}`} value={img.width} onChange={(e) => void update(img, { width: e.target.value as LetterImage['width'] })} className={`${inputCls} h-8 w-24 text-xs`}>
                <option value="full">عرض كامل</option>
                <option value="half">نصف عرض</option>
              </select>
              <button type="button" className={btnGhost} onClick={() => void remove(img)}>
                حذف
              </button>
            </div>
          ))}
        </div>
      ) : null}
      {err ? <Notice kind="error">{err}</Notice> : null}
    </div>
  );
}

/** دالة الملاءمة من نصها المشترك مع ورقة الـPDF (مصدر واحد) */
let fitFn: ((root: ParentNode, width?: number) => void) | null = null;
function fitPreviewTables(root: HTMLElement) {
  fitFn ??= new Function(`${LETTER_TABLE_FIT_JS}; return sufraaFitTables;`)() as (root: ParentNode, width?: number) => void;
  fitFn(root);
}
