'use client';

import { inputCls } from '@/components/ui';
import { SURAHS, type PosInput } from '@/lib/quran';


// الموضع (D161، بطلب المالك): سطر واحد «السورة · من الآية · إلى الآية». وحين يمتد إلى سورة أخرى تُعطَّل «إلى الآية» الأولى
// (يحفظ حتى آخر سورته)، وتظهر سورة النهاية تلقائياً بحسب اتجاه الطالب (التالية «تنازلي»، والسابقة «تصاعدي») مع آية النهاية،
// و«×» يلغي الامتداد ويعيد تفعيل آية النهاية الأولى. والتسجيل التالي يبدأ بعد آية النهاية المسجلة.
export function PosFields({ idp, value, onChange, disabled, direction }: { idp: string; value: PosInput; onChange: (v: PosInput) => void; disabled: boolean; direction?: string | null }) {
  const multi = !!value.endSurah;
  const set = (patch: Partial<PosInput>) => onChange({ ...value, ...patch });
  const cur = SURAHS[Number(value.surah) - 1];
  const endCur = multi ? SURAHS[Number(value.endSurah) - 1] : undefined;
  const label = 'mb-1 block text-xs font-bold text-ink-muted';
  const adjacent = cur ? (direction === 'desc' ? (cur.number === 1 ? 114 : cur.number - 1) : cur.number === 114 ? 1 : cur.number + 1) : null;
  return (
    <div className="mt-2 space-y-2">
      <div>
        <label htmlFor={`${idp}-s`} className={label}>السورة</label>
        <select id={`${idp}-s`} value={value.surah} disabled={disabled} onChange={(e) => set({ surah: e.target.value, endSurah: '' })} className={`${inputCls} w-full`}>
          <option value="">اختر السورة</option>
          {SURAHS.map((s) => (
            <option key={s.number} value={s.number}>
              {s.number}. {s.name} ({s.count})
            </option>
          ))}
        </select>
      </div>
      <div className="grid grid-cols-2 gap-2">
        <div>
          <label htmlFor={`${idp}-f`} className={label}>من الآية</label>
          <input id={`${idp}-f`} value={value.from} disabled={disabled} onChange={(e) => set({ from: e.target.value })} inputMode="numeric" dir="ltr" className={`${inputCls} w-full`} />
        </div>
        <div>
          <label htmlFor={`${idp}-t`} className={label}>
            إلى الآية{cur ? <span className="font-normal"> · آخرها {cur.count}</span> : null}
          </label>
          {multi ? (
            // يمتد إلى سورة أخرى: يحفظ حتى آخر سورة البداية
            <input id={`${idp}-t`} value={cur ? String(cur.count) : ''} disabled readOnly dir="ltr" className={`${inputCls} w-full bg-paper text-ink-muted`} />
          ) : (
            <input id={`${idp}-t`} value={value.to} disabled={disabled} onChange={(e) => set({ to: e.target.value })} inputMode="numeric" dir="ltr" className={`${inputCls} w-full`} />
          )}
        </div>
      </div>
      {multi ? (
        <div className="rounded-xl border border-gold/50 bg-gold-soft/50 p-2">
          <div className="grid grid-cols-[1fr_6rem_auto] items-end gap-2">
            <div>
              <label htmlFor={`${idp}-e`} className={label}>تمتد إلى سورة</label>
              <select id={`${idp}-e`} value={value.endSurah} disabled={disabled} onChange={(e) => set({ endSurah: e.target.value })} className={`${inputCls} w-full`}>
                {SURAHS.filter((s) => s.number !== Number(value.surah || 0)).map((s) => (
                  <option key={s.number} value={s.number}>
                    {s.number}. {s.name} ({s.count})
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label htmlFor={`${idp}-et`} className={label}>آية النهاية{endCur ? <span className="font-normal"> · {endCur.count}</span> : null}</label>
              <input id={`${idp}-et`} value={value.to} disabled={disabled} onChange={(e) => set({ to: e.target.value })} inputMode="numeric" dir="ltr" className={`${inputCls} w-full`} />
            </div>
            <button
              type="button"
              disabled={disabled}
              onClick={() => set({ endSurah: '', to: '' })}
              aria-label="إلغاء الامتداد"
              title="إلغاء الامتداد"
              className="mb-1 grid h-9 w-9 place-items-center rounded-lg border border-line bg-white text-lg font-bold text-bad-fg hover:bg-bad-bg"
            >
              ×
            </button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3 text-xs">
          {cur ? (
            <button type="button" disabled={disabled} onClick={() => set({ to: String(cur.count) })} className="font-bold text-primary-container hover:underline">
              حتى نهاية السورة ({cur.count})
            </button>
          ) : null}
          {adjacent ? (
            <button type="button" disabled={disabled} onClick={() => set({ endSurah: String(adjacent), to: '' })} className="text-ink-muted hover:underline">
              يمتد إلى سورة أخرى
            </button>
          ) : null}
        </div>
      )}
    </div>
  );
}
