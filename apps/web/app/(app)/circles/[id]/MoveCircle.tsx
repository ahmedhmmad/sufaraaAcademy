'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { defaultSelected, defaultTeacher, moveArgs, teacherChoices, type MoveInfo, type MoveLink } from '@/lib/circle-move';
import { useAction } from '@/lib/use-action';

function LinkLine({ label, link }: { label: string; link: MoveLink }) {
  return (
    <p className="text-sm">
      <span className="font-bold text-gold-700">{label} :</span>{' '}
      <Link href={`/circles/${link.id}?tab=info`} className="font-bold text-navy hover:underline">{link.name}</Link>
      <span className="text-ink-muted"> ({link.center}) في {link.at.slice(0, 10)}</span>
    </p>
  );
}

/**
 * نقل حلقة تحفيظ إلى مركز آخر (spec/90، للإدارة): حلقة جديدة بخصائصها في المركز الجديد، ومعلمها، وطلابها المحددون.
 * ويعرض لكل قارئ «منقولة من / نُقلت إلى».
 */
export function MoveCircle({ circleId, name }: { circleId: string; name: string }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [info, setInfo] = useState<MoveInfo | null>(null);
  const [center, setCenter] = useState('');
  const [preview, setPreview] = useState<MoveInfo['preview'] | null>(null);
  const [teacher, setTeacher] = useState('');
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [newName, setNewName] = useState(name);

  useEffect(() => {
    let live = true;
    void rpc<MoveInfo | null>('circle_center_transfer_info', { p_circle: circleId }).then((r) => live && r.ok && setInfo(r.data));
    return () => { live = false; };
  }, [circleId]);

  useEffect(() => {
    setPreview(null);
    if (!center) return;
    let live = true;
    void rpc<MoveInfo | null>('circle_center_transfer_info', { p_circle: circleId, p_to_center: center }).then((r) => {
      if (!live || !r.ok || !r.data?.preview) return;
      const p = r.data.preview;
      setPreview(p);
      setTeacher(defaultTeacher(p));
      setSelected(new Set(defaultSelected(p)));
    });
    return () => { live = false; };
  }, [circleId, center]);

  if (!info) return null;
  const links = (
    <>
      {info.from ? <LinkLine label="منقولة من" link={info.from} /> : null}
      {info.to ? <LinkLine label="نُقلت إلى" link={info.to} /> : null}
    </>
  );
  if (!info.can || !info.centers.length) return info.from || info.to ? <div className="space-y-1">{links}</div> : null;

  const choices = preview ? teacherChoices(preview) : [];
  const chosen = choices.find((t) => t.id === teacher);
  const inactive = preview ? preview.students.filter((s) => !s.active) : [];
  const toggle = (id: string) => setSelected((cur) => { const n = new Set(cur); if (n.has(id)) n.delete(id); else n.add(id); return n; });

  async function submit() {
    if (!preview) return;
    const centerName = info?.centers.find((c) => c.id === center)?.name ?? '';
    if (!window.confirm(`نقل «${name}» إلى ${centerName} مع ${selected.size} طالباً؟`)) return;
    await run(() => rpc<{ circle_id: string }>('transfer_circle_to_center', moveArgs(circleId, center, teacher, preview, selected, newName, name)), {
      refresh: false,
      onOk: (d) => router.push(`/circles/${d.circle_id}?tab=info`),
    });
  }

  return (
    <div className="space-y-3">
      {links}
      <details className="rounded-2xl border border-line bg-white p-5 shadow-card">
        <summary className="cursor-pointer text-sm font-bold text-navy">نقل الحلقة إلى مركز آخر</summary>
        <div className="mt-4 space-y-4">
          <p className="text-xs text-ink-muted">
            تُنشأ في المركز الجديد حلقة بخصائص هذه الحلقة وجدولها، ويُسند إليها المعلم، وينتقل إليها الطلاب المحددون ويصير المركز الجديد مركزهم الأساسي.
            يبقى سجل هذه الحلقة (الحضور والتسميع والتقارير) في مركزها، وتُؤرشف إن لم يبقَ فيها طالب.
          </p>
          <Field label="المركز الجديد" htmlFor="mv-center">
            <select id="mv-center" value={center} onChange={(e) => setCenter(e.target.value)} className={`${inputCls} min-w-52`}>
              <option value="">اختر المركز</option>
              {info.centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>

          {center && !preview ? <p className="text-sm text-ink-muted">…</p> : null}
          {preview ? (
            <>
              <Field label="المعلم" htmlFor="mv-teacher">
                <select id="mv-teacher" value={teacher} onChange={(e) => setTeacher(e.target.value)} className={`${inputCls} min-w-52`}>
                  <option value="">اختر المعلم</option>
                  {choices.map((t) => <option key={t.id} value={t.id}>{t.name}{t.moves ? ' (يُنقل مع الحلقة)' : ''}</option>)}
                </select>
              </Field>
              {chosen?.moves ? (
                <Notice>
                  المعلم ما زال في المركز القديم: ينتقل إلى المركز الجديد
                  {preview.teacher?.releases.length ? <>، ويُفكّ من: <b>{preview.teacher.releases.join('، ')}</b></> : null}.
                  {preview.teacher?.is_supervisor ? ' وهو مشرف المركز القديم، فلا يُنقل قبل استبداله.' : null}
                </Notice>
              ) : null}

              <Field label="اسم الحلقة في المركز الجديد" htmlFor="mv-name" hint={preview.name_taken && newName.trim() === name ? 'في المركز الجديد حلقة بهذا الاسم: اكتب اسماً آخر' : undefined}>
                <input id="mv-name" value={newName} onChange={(e) => setNewName(e.target.value)} className={`${inputCls} min-w-52`} />
              </Field>

              <div>
                <p className="mb-2 text-sm font-bold text-navy">الطلاب المنقولون ({selected.size})</p>
                <ul className="grid gap-1.5 md:grid-cols-2">
                  {preview.students.filter((s) => s.active).map((s) => (
                    <li key={s.id}>
                      <label className="flex cursor-pointer items-start gap-2 text-sm">
                        <input type="checkbox" checked={selected.has(s.id)} onChange={() => toggle(s.id)} className="mt-1 accent-navy" />
                        <span>
                          <span className="font-bold text-navy">{s.name}</span>
                          {s.others.length ? <span className="block text-xs text-ink-muted">يبقى في: {s.others.join('، ')}</span> : null}
                        </span>
                      </label>
                    </li>
                  ))}
                </ul>
                <p className="mt-2 text-xs text-ink-muted">من يُلغى تحديده يبقى في هذه الحلقة، فتبقى نشطة بلا معلم ليتصرف فيه مشرف المركز.</p>
                {inactive.length ? <p className="mt-1 text-xs text-ink-muted">طلاب غير نشطين يبقون في هذه الحلقة: {inactive.map((s) => s.name).join('، ')}</p> : null}
              </div>

              {preview.exams || preview.activities || preview.transfer_requests ? (
                <Notice>
                  {preview.exams ? <span className="block">اختبارات قائمة للحلقة: {preview.exams} (تبقى في المركز القديم)</span> : null}
                  {preview.activities ? <span className="block">فعاليات قائمة: {preview.activities} (تبقى في المركز القديم)</span> : null}
                  {preview.transfer_requests ? <span className="block">طلبات نقل قائمة: {preview.transfer_requests} (تُلغى طلبات المنقولين)</span> : null}
                </Notice>
              ) : null}

              <button type="button" className={btnPrimary} disabled={busy || !ready || !teacher || !newName.trim()} onClick={() => void submit()}>
                {busy ? '…' : 'نقل الحلقة'}
              </button>
            </>
          ) : null}
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </details>
    </div>
  );
}
