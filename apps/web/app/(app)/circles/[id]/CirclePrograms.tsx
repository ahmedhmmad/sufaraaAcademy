'use client';

// برامج حلقة التحفيظ (D229، يعدّل D104): كل برامج التحفيظ النشطة مسموحة في كل حلقة تحفيظ،
// والقائمة تُضبط في القاعدة من «برامج التحفيظ» (D128) في الإعدادات، فلا اختيار هنا.
import { useHifzPrograms } from '@/lib/use-hifz-programs';

export function CirclePrograms({ programs }: { programs: string[] }) {
  const { rows } = useHifzPrograms();
  const list = rows.filter((r) => programs.includes(r.code));
  return (
    <div className="space-y-2">
      <p className="text-sm font-bold text-navy">برامج الحلقة</p>
      <div className="flex flex-wrap gap-2">
        {list.map((p) => (
          <span key={p.code} className="inline-flex items-center rounded-full border border-line bg-gold-soft px-3 py-1 text-sm font-bold text-navy">
            {p.name}{p.measure === 'book' ? ` (كتاب «${p.book_title}» ${p.book_pages} صفحة)` : ''}
          </span>
        ))}
      </div>
      <p className="text-xs text-ink-muted">
        كل برامج التحفيظ متاحة في كل حلقة تحفيظ، ولكل طالب برنامج واحد منها يُحدَّد عند تسجيله ويمكن تعديله. وتُضاف البرامج أو تُوقف من «برامج التحفيظ» في الإعدادات.
      </p>
    </div>
  );
}
