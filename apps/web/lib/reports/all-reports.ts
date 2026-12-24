// ملف كل تقارير الشهر (D284، spec/122): اختيار الحلقات، وفهرس الملف، وأرقام صفحاته.
import { paginate } from './circle-export';

/** حلقة من month_export_circles */
export interface MonthExportCircle {
  id: string;
  name: string;
  type: 'hifz' | 'course';
  center_id: string;
  center: string;
  teacher: string | null;
  /** false = موقوفة الآن ولها بيانات في الشهر */
  active: boolean;
  has_data: boolean;
}

export interface ExportFilter {
  /** YYYY-MM */
  m: string;
  /** حلقات التحفيظ والدورات في ملفين مستقلين، لا يُخلطان */
  type: 'hifz' | 'course';
  center?: string;
}

export const KIND_REPORTS = { hifz: 'تقارير حلقات التحفيظ', course: 'تقارير الدورات' } as const;

export function filterCircles<T extends Pick<MonthExportCircle, 'type' | 'center_id'>>(list: T[], f: Partial<Omit<ExportFilter, 'm'>>): T[] {
  return list.filter((c) => (!f.type || c.type === f.type) && (!f.center || c.center_id === f.center));
}

/** مسار صفحة الطباعة المجمَّعة بالفلاتر المختارة */
export function allReportsPath(f: ExportFilter): string {
  const q = new URLSearchParams({ m: f.m, t: f.type });
  if (f.center) q.set('c', f.center);
  return `/report-print/all?${q.toString()}`;
}

/** اسم الملف: النوع، والمركز إن اختير، والشهر */
export function allReportsFileBase(f: { m: string; type: 'hifz' | 'course'; center?: string | null }): string {
  return [KIND_REPORTS[f.type], f.center, f.m].filter(Boolean).join('-').replace(/[\\/:*?"<>|]+/g, '-');
}

export interface IndexRow {
  circle: MonthExportCircle;
  /** أول صفحة لتقريرها في الملف، أو null لمن لا بيانات له */
  page: number | null;
}

const INDEX_PAGE = { first: 18, rest: 19, lastReserve: 1 };

/**
 * صفحات الفهرس بأرقام صفحات الملف: التقارير بترتيب القائمة بعد الفهرس مباشرة.
 * pageCounts: عدد صفحات تقرير كل حلقة لها بيانات (بمعرّفها).
 */
export function buildIndex(circles: MonthExportCircle[], pageCounts: Map<string, number>): IndexRow[][] {
  let next = paginate(circles, INDEX_PAGE).length + 1;
  const rows = circles.map((circle) => {
    const count = pageCounts.get(circle.id);
    if (!count) return { circle, page: null };
    const page = next;
    next += count;
    return { circle, page };
  });
  return paginate(rows, INDEX_PAGE);
}

/** ينفّذ fn على العناصر بترتيبها، `limit` منها معاً على الأكثر؛ وأول خطأ يوقف الكل */
export async function mapLimit<T, R>(items: T[], limit: number, fn: (item: T) => Promise<R>): Promise<R[]> {
  const out = new Array<R>(items.length);
  let i = 0;
  await Promise.all(
    Array.from({ length: Math.min(limit, items.length) }, async () => {
      while (i < items.length) {
        const k = i++;
        out[k] = await fn(items[k]!);
      }
    }),
  );
  return out;
}
