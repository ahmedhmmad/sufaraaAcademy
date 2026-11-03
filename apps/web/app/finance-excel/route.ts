// تصدير التقارير المالية إلى Excel (10-3): ?kind=report|donors|statement&from&to[&account]. الصلاحية في القاعدة.
import { NextResponse } from 'next/server';
import { buildSheetsWorkbook, type Sheet } from '@/lib/reports/finance-xlsx';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const num = (v: unknown) => Number(v ?? 0);
const TYPE_AR: Record<string, string> = { asset: 'أصول', liability: 'التزامات', income: 'إيرادات', expense: 'مصروفات', equity: 'حقوق ملكية' };

export async function GET(request: Request) {
  const url = new URL(request.url);
  const kind = url.searchParams.get('kind');
  const today = new Date().toISOString().slice(0, 10);
  const from = DATE.test(url.searchParams.get('from') ?? '') ? url.searchParams.get('from')! : `${today.slice(0, 7)}-01`;
  const to = DATE.test(url.searchParams.get('to') ?? '') ? url.searchParams.get('to')! : today;
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const period: [string, string] = ['الفترة', `من ${from} إلى ${to}`];
  let sheets: Sheet[] = [];
  let file = '';

  if (kind === 'report') {
    const { data, error } = await supabase.rpc('finance_report', { p_from: from, p_to: to });
    if (error) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
    const rows = (data ?? []) as { code: string; name: string; type: string; currency: string; debit: number; credit: number }[];
    sheets = [...new Set(rows.map((r) => r.currency))].map((c) => {
      const list = rows.filter((r) => r.currency === c);
      const income = list.filter((r) => r.type === 'income').reduce((s, r) => s + num(r.credit) - num(r.debit), 0);
      const expense = list.filter((r) => r.type === 'expense').reduce((s, r) => s + num(r.debit) - num(r.credit), 0);
      return {
        name: c, title: `التقرير المالي (${c})`,
        info: [period, ['الإيرادات', String(income)], ['المصروفات', String(expense)], ['الصافي', String(income - expense)]],
        columns: [{ title: 'الرمز', width: 16 }, { title: 'الحساب', width: 34 }, { title: 'النوع', width: 14 }, { title: 'مدين', width: 16, money: true }, { title: 'دائن', width: 16, money: true }],
        rows: list.map((r) => [r.code, r.name, TYPE_AR[r.type] ?? r.type, num(r.debit), num(r.credit)]),
        total: ['', 'المجموع', '', list.reduce((s, r) => s + num(r.debit), 0), list.reduce((s, r) => s + num(r.credit), 0)],
      };
    });
    file = `التقرير المالي ${from}`;
  } else if (kind === 'donors') {
    const { data, error } = await supabase.rpc('donors_report', { p_from: from, p_to: to });
    if (error) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
    const rows = (data ?? []) as { donor: string; currency: string; count: number; cash: number; in_kind: number; purposes: string | null; last_date: string }[];
    sheets = [...new Set(rows.map((r) => r.currency))].map((c) => {
      const list = rows.filter((r) => r.currency === c);
      return {
        name: c, title: `تقرير المتبرعين (${c})`, info: [period],
        columns: [{ title: 'المتبرع', width: 30 }, { title: 'عدد التبرعات', width: 12 }, { title: 'النقدي', width: 16, money: true }, { title: 'العيني (تقديري)', width: 16, money: true }, { title: 'الأغراض', width: 34 }, { title: 'آخر تبرع', width: 13 }],
        rows: list.map((r) => [r.donor, num(r.count), num(r.cash), num(r.in_kind), r.purposes, r.last_date]),
        total: ['المجموع', list.reduce((s, r) => s + num(r.count), 0), list.reduce((s, r) => s + num(r.cash), 0), list.reduce((s, r) => s + num(r.in_kind), 0), '', ''],
      };
    });
    file = `تقرير المتبرعين ${from}`;
  } else if (kind === 'statement') {
    const account = url.searchParams.get('account') ?? '';
    if (!UUID_RE.test(account)) return NextResponse.json({ code: 'validation_failed' }, { status: 400 });
    const { data, error } = await supabase.rpc('account_statement', { p_account: account, p_from: from, p_to: to });
    if (error || !data) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
    const d = data as { account: { code: string; name: string; currency: string }; opening: number; lines: { date: string; number: number; description: string; debit: number; credit: number; balance: number }[] };
    const closing = d.lines.length ? num(d.lines[d.lines.length - 1]!.balance) : num(d.opening);
    sheets = [{
      name: d.account.code, title: `كشف حساب: ${d.account.name}`,
      info: [period, ['الحساب', `${d.account.code} · ${d.account.currency}`], ['الرصيد الافتتاحي', String(num(d.opening))], ['الرصيد الختامي', String(closing)]],
      columns: [{ title: 'التاريخ', width: 13 }, { title: 'رقم القيد', width: 10 }, { title: 'البيان', width: 40 }, { title: 'مدين', width: 15, money: true }, { title: 'دائن', width: 15, money: true }, { title: 'الرصيد', width: 16, money: true }],
      rows: d.lines.map((l) => [l.date, num(l.number), l.description, num(l.debit), num(l.credit), num(l.balance)]),
      total: ['', '', 'المجموع', d.lines.reduce((s, l) => s + num(l.debit), 0), d.lines.reduce((s, l) => s + num(l.credit), 0), closing],
    }];
    file = `كشف حساب ${d.account.code} ${from}`;
  } else {
    return NextResponse.json({ code: 'validation_failed' }, { status: 400 });
  }

  if (!sheets.length) sheets = [{ name: 'فارغ', title: 'لا بيانات في الفترة', info: [period], columns: [{ title: '—', width: 30 }], rows: [] }];
  const buffer = await buildSheetsWorkbook(sheets).xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${file}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
