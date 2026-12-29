/** إعداد يُضبط في مكانه: سطر بعنوانه وحالته، ويُفتح نموذجه بالضغط (D302). */
export function Panel({ title, text, value, children }: { title: string; text: string; value?: string; children: React.ReactNode }) {
  return (
    <details className="group rounded-2xl border border-line bg-white shadow-card open:border-gold">
      <summary className="flex cursor-pointer list-none items-center gap-3 p-4 [&::-webkit-details-marker]:hidden">
        <span className="min-w-0 flex-1">
          <span className="block text-base font-extrabold text-navy">{title}</span>
          <span className="mt-1 block text-sm leading-6 text-ink-muted">{text}</span>
        </span>
        {value ? <span className="shrink-0 rounded-lg bg-gold-soft px-3 py-1 text-sm font-bold text-gold-700">{value}</span> : null}
        <span aria-hidden="true" className="shrink-0 text-ink-muted transition group-open:rotate-180">▾</span>
      </summary>
      <div className="border-t border-line p-5">{children}</div>
    </details>
  );
}
