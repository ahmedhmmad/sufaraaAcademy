// هيكل التحميل (spec/89): يظهر فور النقر على رابط داخل التطبيق إلى أن تصل بيانات الصفحة من الخادم.
// بألوان الهوية فقط: ترويسة كحلية كصفحات الكيانات، وبطاقات بيضاء بتظليل كحلي فاتح.

function Bar({ className }: { className: string }) {
  return <span className={`block animate-pulse rounded-lg ${className}`} aria-hidden="true" />;
}

/** هيكل صفحة كيان (حلقة، دورة، مركز…): ترويسة، ومؤشرات، وتبويبات، وجدول */
export function EntitySkeleton({ label }: { label: string }) {
  return (
    <div role="status" aria-live="polite" className="space-y-6">
      <span className="sr-only">{label}</span>
      <section className="rounded-[18px] bg-navy-gradient p-6 shadow-lift md:p-8">
        <Bar className="h-3 w-24 bg-gold-300/40" />
        <Bar className="mt-4 h-7 w-64 max-w-full bg-white/20" />
        <div className="mt-4 flex flex-wrap gap-3">
          <Bar className="h-4 w-20 bg-white/15" />
          <Bar className="h-4 w-32 bg-white/15" />
          <Bar className="h-4 w-24 bg-white/15" />
        </div>
      </section>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {[0, 1, 2, 3].map((i) => (
          <div key={i} className="relative overflow-hidden rounded-2xl border border-line bg-white p-5 pt-6 shadow-card">
            <span className={`absolute inset-x-0 top-0 h-1.5 ${i % 2 ? 'bg-gold' : 'bg-navy'}`} aria-hidden="true" />
            <Bar className="h-3 w-24 bg-navy-50" />
            <Bar className="mt-3 h-7 w-16 bg-navy-50" />
          </div>
        ))}
      </div>
      <div className="flex gap-2 border-b border-line pb-2">
        {[0, 1, 2, 3].map((i) => (
          <Bar key={i} className="h-8 w-28 bg-navy-50" />
        ))}
      </div>
      <TableSkeleton />
    </div>
  );
}

/** هيكل عام لأي صفحة: عنوان وجدول */
export function PageSkeleton({ label }: { label: string }) {
  return (
    <div role="status" aria-live="polite" className="space-y-6">
      <span className="sr-only">{label}</span>
      <Bar className="h-8 w-56 max-w-full bg-navy-50" />
      <TableSkeleton />
    </div>
  );
}

function TableSkeleton() {
  return (
    <div className="overflow-hidden rounded-2xl border border-line bg-white shadow-card">
      <div className="bg-gold-soft px-4 py-3">
        <Bar className="h-4 w-40 bg-gold/30" />
      </div>
      <div className="divide-y divide-line">
        {[0, 1, 2, 3, 4].map((i) => (
          <div key={i} className={`flex gap-4 px-4 py-3 ${i % 2 ? 'bg-navy-50/50' : ''}`}>
            <Bar className="h-4 w-40 bg-navy-50" />
            <Bar className="h-4 w-20 bg-navy-50" />
            <Bar className="h-4 w-20 bg-navy-50" />
          </div>
        ))}
      </div>
    </div>
  );
}
