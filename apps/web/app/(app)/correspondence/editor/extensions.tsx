'use client';

// امتدادات محرّر الكتاب المباشر في المتصفح (spec/86): المخطط من schema.ts، وهنا عرض الصورة في مكانها بأدواتها.
import { createContext, useContext, useEffect, useState } from 'react';
import { NodeViewWrapper, ReactNodeViewRenderer, type ReactNodeViewProps } from '@tiptap/react';
import { LetterImageNode, letterSchemaExtensions } from './schema';

export interface LetterImage {
  id: string;
  n: number;
  file_name: string;
  width: 'full' | 'half';
  caption: string | null;
}

/** صور الكتاب للعقدة داخل المحرّر: بياناتها وتعديلها وحذفها (الحالة في BodyEditor) */
export interface ImagesApi {
  byN: Map<number, LetterImage>;
  update: (img: LetterImage, p: Partial<Pick<LetterImage, 'width' | 'caption'>>) => void;
  /** يحذف ملف الصورة من المسودة؛ يعيد true إن حُذف */
  removeFile: (img: LetterImage) => Promise<boolean>;
}
export const ImagesCtx = createContext<ImagesApi | null>(null);

function ImageView({ node, deleteNode, selected }: ReactNodeViewProps) {
  const api = useContext(ImagesCtx);
  const n = Number(node.attrs.n);
  const img = api?.byN.get(n);
  const [caption, setCaption] = useState(img?.caption ?? '');
  // صور الكتاب تُحمَّل بعد فتح المحرّر، فالتعليق يتبعها حين تصل
  useEffect(() => setCaption(img?.caption ?? ''), [img?.id, img?.caption]);
  const chip = 'rounded-lg border border-line bg-white px-2 py-1 text-xs font-bold text-navy hover:bg-navy-50';
  return (
    <NodeViewWrapper
      as="figure"
      data-letter-image={n}
      contentEditable={false}
      className={`lt-img lt-${img?.width ?? 'full'} group relative rounded-lg ${selected ? 'outline outline-2 outline-offset-4 outline-gold' : ''}`}
    >
      {img ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img src={`/api/v1/letter-images/${img.id}`} alt={`صورة ${n}`} draggable={false} />
      ) : (
        <p className="lt-missing">[صورة {n} غير مرفوعة]</p>
      )}
      {img ? (
        <input
          aria-label={`تعليق الصورة ${n}`}
          placeholder="اكتب تعليقاً تحت الصورة (اختياري)"
          value={caption}
          maxLength={200}
          onChange={(e) => setCaption(e.target.value)}
          onBlur={() => caption !== (img.caption ?? '') && api?.update(img, { caption })}
          className="mt-1 w-full border-0 bg-transparent text-center text-[0.8em] text-ink-muted placeholder:text-ink-muted/60 focus:outline-none focus:ring-1 focus:ring-gold"
        />
      ) : null}
      <div className={`mt-1 flex flex-wrap items-center justify-center gap-1 font-sans ${selected ? '' : 'opacity-0 group-hover:opacity-100 focus-within:opacity-100'}`}>
        {img ? (
          <>
            <button type="button" className={`${chip} ${img.width === 'full' ? 'border-gold bg-gold-soft' : ''}`} aria-pressed={img.width === 'full'} onClick={() => api?.update(img, { width: 'full' })}>
              عرض كامل
            </button>
            <button type="button" className={`${chip} ${img.width === 'half' ? 'border-gold bg-gold-soft' : ''}`} aria-pressed={img.width === 'half'} onClick={() => api?.update(img, { width: 'half' })}>
              نصف عرض
            </button>
          </>
        ) : null}
        <button
          type="button"
          className={`${chip} text-bad-fg`}
          onClick={async () => {
            if (!img) return deleteNode();
            if (!window.confirm(`حذف الصورة ${n} من الكتاب؟`)) return;
            if (await api?.removeFile(img)) deleteNode();
          }}
        >
          حذف الصورة
        </button>
      </div>
    </NodeViewWrapper>
  );
}

/** الصورة بعرضها داخل المحرّر (أدوات العرض والتعليق والحذف في مكانها) */
const LetterImageView = LetterImageNode.extend({
  addNodeView() {
    return ReactNodeViewRenderer(ImageView);
  },
});

export const letterExtensions = [...letterSchemaExtensions.filter((e) => e.name !== 'letterImage'), LetterImageView];

export { cleanPastedHtml } from './schema';
