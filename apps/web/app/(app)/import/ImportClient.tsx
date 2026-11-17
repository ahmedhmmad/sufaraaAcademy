'use client';

import { useRef, useState } from 'react';
import { Badge, btnGhost, btnPrimary, Card, Field, inputCls, Notice, Table, td } from '@/components/ui';
import { useHydrated } from '@/components/useHydrated';
import { adminApi, rpc } from '@/lib/client-api';
import { validateRows, type ImportKind, type RowIssue, type ValidRow } from '@/lib/import/rows';
import { downloadResults, downloadTemplate, parseWorkbook } from '@/lib/import/xlsx';

interface Center {
  id: string;
  name: string;
}
interface Outcome {
  rowNumber: number;
  username: string;
  status: string;
  ok: boolean;
  password?: string;
}

export function ImportClient({ studentCenters, teacherCenters }: { studentCenters: Center[]; teacherCenters: Center[] }) {
  const ready = useHydrated();
  const [kind, setKind] = useState<ImportKind>(studentCenters.length ? 'student' : 'teacher');
  const centers = kind === 'student' ? studentCenters : teacherCenters;
  const [centerId, setCenterId] = useState('');
  const [valid, setValid] = useState<ValidRow[] | null>(null);
  const [issues, setIssues] = useState<RowIssue[]>([]);
  const [fileError, setFileError] = useState<string | null>(null);
  const [running, setRunning] = useState(false);
  const [progress, setProgress] = useState(0);
  const [outcomes, setOutcomes] = useState<Outcome[] | null>(null);
  const fileRef = useRef<HTMLInputElement>(null);

  function reset() {
    setValid(null);
    setIssues([]);
    setFileError(null);
    setOutcomes(null);
    setProgress(0);
    if (fileRef.current) fileRef.current.value = '';
  }

  async function onFile(file: File | undefined) {
    reset();
    if (!file) return;
    if (!centerId) return setFileError('اختر المركز أولاً');
    const parsed = await parseWorkbook(file, kind);
    if ('error' in parsed) return setFileError(parsed.error);
    const res = validateRows(kind, centerId, parsed.rows);
    setValid(res.valid);
    setIssues(res.issues);
  }

  async function execute() {
    if (!valid?.length) return;
    setRunning(true);
    const done: Outcome[] = [];
    // D118: الطالب الموجود في المركز لا يُنشأ له حساب ثانٍ؛ يُسجَّل حسابه القائم في الحلقة
    const existing = new Map<number, { username: string; full_name: string }>();
    if (kind === 'student') {
      const ex = await rpc<{ row: string; username: string; full_name: string }[]>('existing_students', {
        p_center: centerId,
        p_rows: valid.map((r) => ({ row: r.rowNumber, full_name: (r.body as { full_name: string }).full_name, birth_date: (r.body as { birth_date?: string }).birth_date ?? null })),
      });
      if (ex.ok) for (const e of ex.data) existing.set(Number(e.row), { username: e.username, full_name: e.full_name });
    }
    for (const [i, row] of valid.entries()) {
      const dup = existing.get(row.rowNumber);
      if (dup) {
        let status = `موجود مسبقاً (${dup.username}): لم يُنشأ حساب جديد`;
        if (row.circle) {
          const placed = await rpc<{ circle: string; already?: boolean }>('import_place_in_circle', { p_center: centerId, p_username: dup.username, p_circle: row.circle, p_start: row.start_date ?? null });
          status = placed.ok ? `موجود مسبقاً (${dup.username})، ${placed.data.already ? 'ومسجَّل في' : 'وسُجّل في'} ${placed.data.circle}` : `موجود مسبقاً (${dup.username})، ولم يُضف للحلقة: ${placed.message}`;
        }
        done.push({ rowNumber: row.rowNumber, username: dup.username, status, ok: false });
        setProgress(i + 1);
        continue;
      }
      const res = await adminApi<{ temporary_password: string }>('/users', row.body);
      let status = res.ok ? 'أُنشئ' : res.message;
      // spec/32 ب-2: التسجيل في الحلقة أو التعيين لها في الخطوة نفسها
      if (res.ok && row.circle) {
        const placed = await rpc<{ circle: string }>('import_place_in_circle', { p_center: centerId, p_username: row.username, p_circle: row.circle, p_start: row.start_date ?? null });
        status = placed.ok ? `أُنشئ و${kind === 'student' ? 'سُجّل في' : 'عُيّن لـ'} ${placed.data.circle}` : `أُنشئ، ولم يُضف للحلقة: ${placed.message}`;
      }
      done.push(
        res.ok
          ? { rowNumber: row.rowNumber, username: row.username, status, ok: true, password: res.data.temporary_password }
          : { rowNumber: row.rowNumber, username: row.username, status, ok: false },
      );
      setProgress(i + 1);
      // الصلاحية أو الجلسة انتهت: لا فائدة من مواصلة بقية الصفوف
      if (!res.ok && (res.code === 'forbidden' || res.code === 'unauthorized')) {
        for (const rest of valid.slice(i + 1)) {
          done.push({ rowNumber: rest.rowNumber, username: rest.username, status: 'لم يُنفَّذ (توقف الاستيراد)', ok: false });
        }
        break;
      }
    }
    setOutcomes(done);
    setRunning(false);
  }

  const created = outcomes?.filter((o) => o.ok).length ?? 0;

  return (
    <div className="space-y-5">
      <Card title="1) اختر النوع والمركز وحمّل القالب">
        <div className="flex flex-wrap items-end gap-3">
          <Field label="ما الذي تستورده؟" htmlFor="imp-kind">
            <select
              id="imp-kind"
              value={kind}
              onChange={(e) => {
                setKind(e.target.value as ImportKind);
                setCenterId('');
                reset();
              }}
              className={inputCls}
            >
              {studentCenters.length ? <option value="student">طلاب</option> : null}
              {teacherCenters.length ? <option value="teacher">معلمون</option> : null}
            </select>
          </Field>
          <Field label="المركز" htmlFor="imp-center">
            <select
              id="imp-center"
              value={centerId}
              onChange={(e) => {
                setCenterId(e.target.value);
                reset();
              }}
              className={`${inputCls} min-w-48`}
            >
              <option value="" disabled>
                اختر المركز
              </option>
              {centers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </Field>
          <button type="button" className={btnGhost} disabled={!ready} onClick={() => downloadTemplate(kind)}>
            تنزيل القالب (Excel)
          </button>
        </div>
      </Card>

      <Card title="2) ارفع الملف المعبّأ">
        <input
          ref={fileRef}
          type="file"
          accept=".xlsx"
          disabled={!ready || running || !centerId}
          onChange={(e) => onFile(e.target.files?.[0])}
          className="block text-sm file:me-3 file:rounded-lg file:border-0 file:bg-navy file:px-3 file:py-2 file:text-white disabled:opacity-50"
        />
        {!centerId ? <p className="mt-2 text-sm text-ink-muted">اختر المركز لتفعيل الرفع.</p> : null}
        {fileError ? (
          <div className="mt-3">
            <Notice kind="error">{fileError}</Notice>
          </div>
        ) : null}
      </Card>

      {valid ? (
        <Card title="3) نتيجة التحقق">
          <p className="mb-3 text-sm">
            <Badge tone="green">{valid.length} صف صالح</Badge> <Badge tone={issues.length ? 'gold' : 'gray'}>{issues.length} صف به أخطاء</Badge>
          </p>
          {issues.length ? (
            <>
              <Table head={['الصف', 'المشكلة']}>
                {issues.map((i) => (
                  <tr key={i.rowNumber}>
                    <td className={`${td} tabular-nums`}>{i.rowNumber}</td>
                    <td className={td}>{i.messages.join('، ')}</td>
                  </tr>
                ))}
              </Table>
              <p className="mt-3 text-sm text-ink-muted">الصفوف ذات الأخطاء لن تُستورد. صحّحها في الملف وأعد رفعه، أو استورد الصالحة الآن.</p>
            </>
          ) : null}
          {!outcomes ? (
            <div className="mt-4 flex items-center gap-3">
              <button type="button" className={btnPrimary} disabled={running || !valid.length} onClick={execute}>
                {running ? `جارٍ الإنشاء… ${progress} / ${valid.length}` : `استيراد ${valid.length} صف`}
              </button>
              {running ? <span className="text-sm text-ink-muted">لا تغلق الصفحة حتى ينتهي.</span> : null}
            </div>
          ) : null}
        </Card>
      ) : null}

      {outcomes ? (
        <Card title="4) تقرير الاستيراد">
          <p className="mb-3 text-sm">
            <Badge tone="green">{created} أُنشئ</Badge> <Badge tone={outcomes.length - created ? 'gold' : 'gray'}>{outcomes.length - created} لم يُنشأ</Badge>
          </p>
          <Table head={['الصف', 'اسم المستخدم', 'النتيجة', 'كلمة المرور المؤقتة']}>
            {outcomes.map((o) => (
              <tr key={o.rowNumber}>
                <td className={`${td} tabular-nums`}>{o.rowNumber}</td>
                <td className={td} dir="ltr">
                  <span className="font-mono text-xs">{o.username}</span>
                </td>
                <td className={td}>{o.status}</td>
                <td className={td} dir="ltr">
                  <span className="font-mono text-xs">{o.password ?? ''}</span>
                </td>
              </tr>
            ))}
          </Table>
          <div className="mt-4 flex flex-wrap items-center gap-3">
            <button type="button" className={btnPrimary} onClick={() => downloadResults(kind, outcomes)}>
              تنزيل النتائج مع كلمات المرور (Excel)
            </button>
            <button type="button" className={btnGhost} onClick={reset}>
              استيراد ملف آخر
            </button>
          </div>
          <p className="mt-3 text-sm text-ink-muted">كلمات المرور لا تُعرض مرة أخرى بعد مغادرة هذه الصفحة. احفظ الملف في مكان آمن وسلّمها لأصحابها ثم احذفه.</p>
        </Card>
      ) : null}
    </div>
  );
}
