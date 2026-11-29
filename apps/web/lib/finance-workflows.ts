export const FINANCE_CURRENCIES = ['ILS', 'USD', 'EGP', 'GBP', 'EUR'] as const;
export const COLLECTION_METHODS = {
  cash: 'نقد',
  bank: 'حوالة بنكية',
  card: 'بطاقة',
  electronic: 'دفع إلكتروني',
  other: 'أخرى',
} as const;
export type FinanceCurrency = (typeof FINANCE_CURRENCIES)[number];
export type FinanceMethod = keyof typeof COLLECTION_METHODS;
export type FinanceSource = FinanceMethod | 'opening' | 'transfer';
export const FINANCE_SOURCE_LABELS: Record<FinanceSource, string> = {
  ...COLLECTION_METHODS, opening: 'رصيد افتتاحي', transfer: 'تحويل داخلي',
};
export type Amounts = Record<string, string>;
export const FINANCE_STATUS: Record<string, string> = {
  missing: 'بانتظار سعر الصرف',
  fixed: 'السعر مثبّت',
  pending: 'بانتظار الاعتماد',
  approved: 'معتمد وجاهز للصرف',
  rejected: 'مرفوض',
  awaiting_invoice: 'مصروف بانتظار الفاتورة',
  paid: 'مصروف',
  draft: 'مسودة',
  submitted: 'بانتظار المشرف العام',
};

export interface FinanceCenter {
  id: string; name: string; today: string;
  can_record: boolean; can_manual: boolean; can_create: boolean; can_decide: boolean;
  can_pay: boolean; treasury_enabled: boolean; can_prepare: boolean; can_approve: boolean;
}
export type RevenueOwner = Pick<FinanceCenter, 'id' | 'name' | 'today' | 'can_record' | 'can_manual'>;
export type ExpenseOwner = Pick<FinanceCenter, 'can_create' | 'can_decide' | 'can_pay'>;
export interface Receipt {
  id: string; number: number; center_id: string | null; center: string; received_on: string;
  account: string; currency: string; amount: string; remaining: string; method: FinanceSource;
  rates: Amounts | null; rate_source: string | null; rate_reason: string | null;
  rate_user: string | null; rate_at: string | null;
}
export interface Allocation {
  receipt_id: string; number: number; account: string; method: FinanceSource; currency: string;
  amount: string; target: string; covered: string; rounding: string; rate: string;
  rate_date: string; rate_source: string | null;
}
export interface AllocationPlan { date: string; payment_attempt: number; funding_scope: 'academy' | 'center'; rows: Allocation[]; shortfall: Amounts; sufficient: boolean }
export interface VoucherReversal {
  id: string; reason: string; reversed_at: string; actor: string | null; allocations: Allocation[];
  invoice_id: string | null; entries: { number: number; currency: string }[];
}
export interface VoucherMetadata {
  payment_attempt: number; can_reverse: boolean; reversals: VoucherReversal[];
}
export interface Voucher {
  id: string; number: number; title: string; center_id: string | null; center: string; amounts: Amounts;
  funded_by_academy: boolean;
  status: string; kind: string; methods: FinanceMethod[] | null; allocations: Allocation[] | null;
  request_id: string | null; request_number: string | null; payroll_id: string | null; invoice_id: string | null;
  can_attach: boolean; files: { id: string; name: string }[];
  created_at: string; decided_at: string | null; paid_on: string | null; paid_at: string | null;
  finalized_at: string | null; creator: string | null; approver: string | null; payer: string | null; buyer: string | null;
}
export interface PayrollRow {
  line_id: string; user_id: string | null; employee: string; job: string | null; section: string;
  circle_id: string | null; circle: string | null; circles: { id: string; name: string }[];
  frequency: 'monthly' | 'quarterly'; currency: string; base: string; bonus: string; deduction: string;
  net: string; due: boolean; from: string; until: string; present: number; absent: number;
}
export interface CenterPayroll {
  id: string; center_id: string; center_name: string; period: string; status: string; version: number;
  rows: PayrollRow[]; totals: Amounts; can_approve: boolean; voucher_id: string | null; voucher_number: number | null; voucher_status: string | null;
}
export interface TransferTerms {
  source_currency: string;
  destination_currency: string;
  source_amount: string;
  destination_amount: string;
  rate: string;
  rate_source: string;
}
export interface AcademyReversalRecord {
  reason: string;
  date: string;
  actor: string | null;
  entries: { number: number; currency: string }[];
}

export interface AcademyTransferData {
  today: string;
  can_record: boolean;
  can_manual: boolean;
  can_reverse: boolean;
  accounts: { id: string; name: string; currency: string }[];
  transfers: (TransferTerms & {
    id: string; number: number; date: string; source: string; destination: string;
    reference: string; receipt_id: string; rates_fixed: boolean; destination_intact: boolean;
    reversal: AcademyReversalRecord | null;
  })[];
}

export interface FinanceData {
  centers: FinanceCenter[];
  academy?: (RevenueOwner & ExpenseOwner) | null;
  can_manage_center_treasuries?: boolean;
  academy_cashboxes?: { id: string; name: string; currency: string; amount: string }[];
  accounts: { id: string; name: string; currency: string; center_id: string | null }[];
  receipts: Receipt[];
  receipt_reversal_metadata?: Record<string, { can_reverse: boolean; used: boolean; reversal: AcademyReversalRecord | null }>;
  balances: { center_id: string | null; center: string; account: string; currency: string; method: FinanceSource; amount: string;
    lots: { id: string; number: number; amount: string; date: string }[] }[];
  vouchers: Voucher[];
  voucher_metadata?: Record<string, VoucherMetadata>;
  requests: { id: string; number: string; title: string; center: string; status: string; amount: string; currency: string }[];
  payroll: CenterPayroll[];
}

export function financeAmount(value: string) {
  const [whole, fraction] = value.split('.');
  const trimmed = fraction?.replace(/0+$/, '');
  return trimmed ? `${whole}.${trimmed}` : whole;
}

export function financeTotals(amounts: Amounts) {
  return Object.entries(amounts).map(([currency, amount]) => `${financeAmount(amount)} ${currency}`).join(' · ');
}

/** Format a positive shortage to two places for display. Confirmation uses the exact plan. */
export function financeShortfall(amounts: Amounts) {
  return Object.entries(amounts).flatMap(([currency, amount]) => {
    const [whole = '0', fraction = ''] = amount.split('.');
    if (!/^\d+$/.test(whole) || !/^\d*$/.test(fraction) || !/[1-9]/.test(amount)) return [];
    const cents = BigInt(whole) * 100n + BigInt(fraction.padEnd(2, '0').slice(0, 2)) + (Number(fraction[2] ?? '0') >= 5 ? 1n : 0n);
    if (!cents) return [`< 0.01 ${currency}`];
    return [`${cents / 100n}.${String(cents % 100n).padStart(2, '0')} ${currency}`];
  }).join(' · ');
}

/** Sum decimal amounts in their original currency without binary floating-point arithmetic. */
export function sumFinanceAmounts(values: Iterable<readonly [string, string | number]>): Amounts {
  const totals = new Map<string, { units: bigint; scale: number }>();
  for (const [currency, value] of values) {
    const [, sign, whole, fraction = ''] = /^(-?)(\d+)(?:\.(\d+))?$/.exec(String(value)) ?? [];
    if (!whole) continue;
    const current = totals.get(currency) ?? { units: 0n, scale: 0 };
    const scale = Math.max(current.scale, fraction.length);
    const units = current.units * 10n ** BigInt(scale - current.scale)
      + BigInt(`${sign}${whole}${fraction.padEnd(scale,'0')}`);
    totals.set(currency, { units, scale });
  }
  return Object.fromEntries(Array.from(totals, ([currency, { units, scale }]) => {
    const absolute = String(units < 0n ? -units : units).padStart(scale + 1, '0');
    const amount = scale ? `${absolute.slice(0, -scale)}.${absolute.slice(-scale)}` : absolute;
    return [currency, `${units < 0n ? '-' : ''}${financeAmount(amount)}`];
  }));
}
