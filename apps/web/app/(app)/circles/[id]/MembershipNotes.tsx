import { membershipFields, type CircleExport } from '@/lib/reports/circle-export';

// أحوال الطلاب وتشكّل الحلقة في الشهر (D189): الرموز بجوار الأسماء في السجل، ومفتاحها والملخص هنا،
// بالأسطر نفسها التي في Excel و PDF.
export function MembershipNotes({ d }: { d: CircleExport }) {
  const notes = membershipFields(d);
  if (!notes.length) return null;
  return (
    <div className="mt-3 space-y-1.5 rounded-2xl border border-line border-t-2 border-t-gold bg-white p-4 text-sm shadow-card">
      {notes.map((f) => (
        <p key={f.label} className="leading-7">
          <span className="font-bold text-gold-700">{f.label} : </span>
          <span className="text-navy">{f.value}</span>
        </p>
      ))}
    </div>
  );
}
