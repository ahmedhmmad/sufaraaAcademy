// D197: رابط «سجل التعديلات» لعنصر (طالب، موظف، حلقة) في ترويسة صفحته؛ يظهر لمن يملك audit.read فقط.
import Link from 'next/link';

export function AuditLink({ subject, show }: { subject: string; show: boolean }) {
  if (!show) return null;
  return (
    <Link
      href={`/audit-log?subject=${encodeURIComponent(subject)}`}
      className="inline-flex h-10 items-center rounded-xl border border-white/30 bg-white/10 px-4 text-sm font-bold text-white hover:bg-white/20"
    >
      سجل التعديلات
    </Link>
  );
}
