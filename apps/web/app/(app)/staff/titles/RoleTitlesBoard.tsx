'use client';

import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface RoleRow {
  role: string;
  title: string;
  global: boolean;
  holders: { id: string; name: string }[];
  count: number;
}

/** صف منصب: المسمّى (تعديل)، وأصحابه (تعيين وإزالة للمناصب العامة) */
function RoleCard({ row, staff, canTitles, canAssign, selfId }: { row: RoleRow; staff: { id: string; name: string }[]; canTitles: boolean; canAssign: boolean; selfId: string }) {
  const title = useAction();
  const assign = useAction();
  const [edit, setEdit] = useState(false);
  const [value, setValue] = useState(row.title);
  const [pick, setPick] = useState('');
  const holderIds = new Set(row.holders.map((h) => h.id));
  return (
    <li className="rounded-2xl border border-line bg-white p-4 shadow-card">
      <div className="flex flex-wrap items-center justify-between gap-2">
        {edit ? (
          <div className="flex flex-1 flex-wrap items-center gap-2">
            <input value={value} maxLength={60} onChange={(e) => setValue(e.target.value)} className={`${inputCls} h-10 max-w-xs`} aria-label="المسمّى" />
            <button
              type="button"
              className={btnPrimary}
              disabled={title.busy || !title.ready}
              onClick={() => title.run(() => rpc('set_role_title', { p_role: row.role, p_title: value }), { success: 'حُفظ المسمّى', onOk: () => setEdit(false) })}
            >
              حفظ
            </button>
            <button type="button" className={btnGhost} onClick={() => { setEdit(false); setValue(row.title); }}>إلغاء</button>
          </div>
        ) : (
          <h3 className="text-base font-extrabold text-primary-container">{row.title}</h3>
        )}
        <div className="flex items-center gap-2">
          {row.global ? (
            <Badge tone={row.holders.length > 1 ? 'gold' : 'gray'}>{row.holders.length} {row.holders.length > 1 ? 'أشخاص' : 'شخص'}</Badge>
          ) : (
            <Badge tone="gray">{row.count} في المراكز</Badge>
          )}
          {canTitles && !edit ? <button type="button" className={btnGhost} onClick={() => setEdit(true)}>تعديل المسمّى</button> : null}
        </div>
      </div>
      {title.error ? <div className="mt-2"><Notice kind="error">{title.error}</Notice></div> : null}

      {row.global ? (
        <div className="mt-3 border-t border-line-soft pt-3">
          {row.holders.length > 1 ? <p className="mb-2 text-xs font-bold text-warn-fg">تنبيه: لهذا المنصب أكثر من شخص.</p> : null}
          <ul className="flex flex-wrap gap-2">
            {row.holders.length ? (
              row.holders.map((h) => (
                <li key={h.id} className="flex items-center gap-1.5 rounded-full border border-line bg-navy-50 py-1 pe-1 ps-3 text-sm font-bold text-navy">
                  {h.name}
                  {canAssign && h.id !== selfId ? (
                    <button
                      type="button"
                      aria-label={`إزالة ${h.name}`}
                      disabled={assign.busy || !assign.ready}
                      onClick={() => assign.run(() => rpc('set_global_role', { p_user: h.id, p_role: row.role, p_grant: false }), { success: `أُزيل ${h.name}` })}
                      className="flex h-6 w-6 items-center justify-center rounded-full text-bad-fg hover:bg-bad-bg"
                    >
                      ×
                    </button>
                  ) : null}
                </li>
              ))
            ) : (
              <li className="text-sm text-ink-muted">لا أحد بعد</li>
            )}
          </ul>
          {canAssign ? (
            <div className="mt-3 flex flex-wrap items-center gap-2">
              <select value={pick} onChange={(e) => setPick(e.target.value)} className={`${inputCls} h-10 max-w-xs`} aria-label={`تعيين شخص في ${row.title}`}>
                <option value="">تعيين شخص…</option>
                {staff.filter((s) => !holderIds.has(s.id) && s.id !== selfId).map((s) => (
                  <option key={s.id} value={s.id}>{s.name}</option>
                ))}
              </select>
              <button
                type="button"
                className={btnPrimary}
                disabled={!pick || assign.busy || !assign.ready}
                onClick={() => assign.run(() => rpc('set_global_role', { p_user: pick, p_role: row.role, p_grant: true }), { success: 'عُيِّن', onOk: () => setPick('') })}
              >
                تعيين
              </button>
            </div>
          ) : null}
          {assign.error ? <div className="mt-2"><Notice kind="error">{assign.error}</Notice></div> : null}
        </div>
      ) : (
        <p className="mt-2 text-xs text-ink-muted">يُعيَّن من صفحة المركز (مشرف المركز) أو بإضافة معلم أو موظف.</p>
      )}
    </li>
  );
}

export function RoleTitlesBoard({ rows, staff, canTitles, canAssign, selfId }: { rows: RoleRow[]; staff: { id: string; name: string }[]; canTitles: boolean; canAssign: boolean; selfId: string }) {
  return (
    <ul className="grid gap-4 lg:grid-cols-2">
      {rows.map((r) => (
        <RoleCard key={r.role} row={r} staff={staff} canTitles={canTitles} canAssign={canAssign} selfId={selfId} />
      ))}
    </ul>
  );
}

/** من يعدّل المسمّيات غير المدير (D116): منحة فردية يمنحها المدير ويسحبها */
export function TitlesDelegates({ delegates, staff }: { delegates: { id: string; name: string }[]; staff: { id: string; name: string }[] }) {
  const { busy, error, ready, run } = useAction();
  const [pick, setPick] = useState('');
  const ids = new Set(delegates.map((d) => d.id));
  return (
    <div className="rounded-2xl border border-gold/40 bg-gold-soft/40 p-4">
      <h3 className="text-sm font-extrabold text-primary-container">من يعدّل المسمّيات غير المدير</h3>
      <ul className="mt-2 flex flex-wrap gap-2">
        {delegates.length ? (
          delegates.map((d) => (
            <li key={d.id} className="flex items-center gap-1.5 rounded-full border border-line bg-white py-1 pe-1 ps-3 text-sm font-bold text-navy">
              {d.name}
              <button type="button" aria-label={`سحب من ${d.name}`} disabled={busy || !ready} onClick={() => run(() => rpc('set_role_titles_delegate', { p_user: d.id, p_grant: false }), { success: 'سُحبت الصلاحية' })} className="flex h-6 w-6 items-center justify-center rounded-full text-bad-fg hover:bg-bad-bg">
                ×
              </button>
            </li>
          ))
        ) : (
          <li className="text-sm text-ink-muted">المدير وحده الآن</li>
        )}
      </ul>
      <div className="mt-3 flex flex-wrap items-center gap-2">
        <select value={pick} onChange={(e) => setPick(e.target.value)} className={`${inputCls} h-10 max-w-xs`} aria-label="منح صلاحية تعديل المسمّيات">
          <option value="">منح الصلاحية لـ…</option>
          {staff.filter((s) => !ids.has(s.id)).map((s) => (
            <option key={s.id} value={s.id}>{s.name}</option>
          ))}
        </select>
        <button type="button" className={btnPrimary} disabled={!pick || busy || !ready} onClick={() => run(() => rpc('set_role_titles_delegate', { p_user: pick, p_grant: true }), { success: 'مُنحت الصلاحية', onOk: () => setPick('') })}>
          منح
        </button>
      </div>
      {error ? <div className="mt-2"><Notice kind="error">{error}</Notice></div> : null}
    </div>
  );
}
