// كشف الرواتب الشهري لكل مركز (D119): PDF على ورق الأكاديمية وExcel بهويتها — رأس ذهبي بنص كحلي، وتظليل كحلي فاتح متناوب.
import ExcelJS from 'exceljs';
import type { SupabaseClient } from '@supabase/supabase-js';
import { BRAND, argb } from '@/lib/brand';
import { polishWorkbook } from './xlsx-polish';

export const PAY_HEADERS = ['م', 'الاسم', 'القسم', 'العمل', 'طريقة الصرف', 'المبلغ', 'مكافأة', 'خصم', 'قسط سلفة', 'الصافي'];
const SECTION: Record<string, string> = { hifz: 'تحفيظ', course: 'دورات' };
const FREQ: Record<string, string> = { monthly: 'شهرياً', every_n: 'دوري', per_graduate: 'لكل تخريج' };
export const CURRENCY_AR: Record<string, string> = { ILS: 'شيكل', USD: 'دولار', EGP: 'جنيه', JOD: 'دينار' };

interface Item { name: string; center_id: string | null; center: string | null; section: string | null; job: string | null; frequency: string | null; qty: number; rate: number | null; base: number; allowances: number; bonuses: number; deductions: number; advance: number; net: number }
interface Run { id: string; year: number; month: number; currency: string; status: string; items: Item[] }
export interface PayGroup { center: string; cells: (string | number)[][]; total: number }
export interface PaySheet { title: string; period: string; currency: string; currencyAr: string; status: string; groups: PayGroup[] }

const n = (v: number) => Math.round(Number(v) * 100) / 100;

export async function loadPaySheet(supabase: SupabaseClient, runId: string, centerId: string | null): Promise<PaySheet | null> {
  const { data } = await supabase.rpc('payroll_data');
  const run = ((data as { runs?: Run[] } | null)?.runs ?? []).find((r) => r.id === runId);
  if (!run) return null;
  const items = run.items.filter((i) => !centerId || i.center_id === centerId);
  const byCenter = new Map<string, Item[]>();
  for (const i of items) byCenter.set(i.center ?? 'عام', [...(byCenter.get(i.center ?? 'عام') ?? []), i]);
  const period = `${run.year}/${String(run.month).padStart(2, '0')}`;
  return {
    title: `كشف رواتب شهر ${period}`,
    period,
    currency: run.currency,
    currencyAr: CURRENCY_AR[run.currency] ?? run.currency,
    status: run.status,
    groups: [...byCenter.entries()].map(([center, xs]) => ({
      center,
      total: n(xs.reduce((s, i) => s + Number(i.net), 0)),
      cells: xs.map((i, k) => [
        k + 1, i.name, SECTION[i.section ?? ''] ?? '—', i.job ?? '—',
        i.frequency === 'per_graduate' ? `${i.qty} × ${n(i.rate ?? 0)}` : (FREQ[i.frequency ?? ''] ?? 'شهرياً'),
        n(Number(i.base) + Number(i.allowances)), n(i.bonuses), n(i.deductions), n(i.advance), n(i.net),
      ]),
    })),
  };
}

export function buildPaySheetWorkbook(s: PaySheet): ExcelJS.Workbook {
  const navy = { argb: argb(BRAND.navy) };
  const edge = { style: 'thin' as const, color: navy };
  const border: Partial<ExcelJS.Borders> = { top: edge, left: edge, bottom: edge, right: edge };
  const center: Partial<ExcelJS.Alignment> = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
  const wb = new ExcelJS.Workbook();
  for (const g of s.groups) {
    const ws = wb.addWorksheet(g.center.replace(/[\\/?*[\]:]/g, ' ').slice(0, 31), { views: [{ rightToLeft: true }], pageSetup: { paperSize: 9, orientation: 'landscape', fitToPage: true, fitToWidth: 1, fitToHeight: 0 } });
    ws.columns = [6, 32, 10, 20, 14, 12, 11, 11, 11, 13].map((width) => ({ width }));
    ws.mergeCells('A1:J1');
    const t = ws.getCell('A1');
    t.value = s.title;
    t.font = { bold: true, size: 16, color: navy };
    t.alignment = center;
    ws.getRow(1).height = 26;
    ws.mergeCells('A2:J2');
    ws.getCell('A2').value = {
      richText: [
        { text: 'المركز : ', font: { bold: true, color: { argb: argb(BRAND.goldText) } } }, { text: g.center, font: { bold: true, color: navy } },
        { text: '    العملة : ', font: { bold: true, color: { argb: argb(BRAND.goldText) } } }, { text: s.currencyAr, font: { bold: true, color: navy } },
      ],
    };
    ws.getCell('A2').alignment = center;
    const head = ws.getRow(4);
    head.values = PAY_HEADERS;
    head.height = 28;
    head.eachCell((c) => {
      c.font = { bold: true, size: 12, color: navy };
      c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
      c.alignment = center;
      c.border = border;
    });
    g.cells.forEach((vals, i) => {
      const row = ws.getRow(5 + i);
      row.values = vals;
      row.height = 22;
      row.eachCell({ includeEmpty: true }, (c, col) => {
        if (col > PAY_HEADERS.length) return;
        c.font = { bold: col === 2 || col === 10, color: navy };
        c.alignment = col === 2 || col === 4 ? { ...center, horizontal: 'right' } : center;
        c.border = border;
        if (i % 2 === 1) c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
      });
    });
    const tr = ws.getRow(5 + g.cells.length);
    ws.mergeCells(`A${tr.number}:I${tr.number}`);
    tr.getCell(1).value = `المجموع: ${g.cells.length} موظفاً`;
    tr.getCell(10).value = g.total;
    for (const col of [1, 10]) {
      const c = tr.getCell(col);
      c.font = { bold: true, color: navy };
      c.alignment = center;
      c.border = border;
      c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.goldSoft) } };
    }
    ws.views = [{ rightToLeft: true, state: 'frozen', ySplit: 4 }];
  }
  if (!s.groups.length) wb.addWorksheet('الكشف');
  return polishWorkbook(wb);
}
