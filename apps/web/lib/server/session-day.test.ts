import { describe, expect, it } from 'vitest';
import { sessionDay } from './session-day';

const NIGHT = new Date('2026-12-31T00:10:00+02:00');
const DAY = new Date('2026-12-31T10:00:00+02:00');
const open = { attendance: null, work: [] };
const done = { attendance: { status: 'absent' }, work: [] };

/** خادم وهمي: يوم المعلم وكشوف حلقاته، ويسجّل ما طُلب منه */
function server(opts: { enabled?: boolean; boards: Record<string, { students: unknown[]; recording_mode?: string }>; closed?: string[] }) {
  const calls: string[] = [];
  const client = {
    rpc: async (fn: string, args: Record<string, string>) => {
      calls.push(`${fn}:${args.p_date ?? args.p_work_date}`);
      if (fn === 'list_teacher_day') {
        return { data: { work_enabled: opts.enabled ?? true, circles: Object.keys(opts.boards).map((id) => ({ id, type: 'hifz', closed: !!opts.closed?.includes(id) })) }, error: null };
      }
      return { data: opts.boards[args.p_circle!], error: null };
    },
  };
  return { client: client as unknown as Parameters<typeof sessionDay>[0], calls };
}

describe('يوم الجلسة عند الفتح بلا تاريخ', () => {
  it('نهاراً: لا يوم سابق ولا أي طلب للخادم', async () => {
    const s = server({ boards: { a: { students: [open] } } });
    expect(await sessionDay(s.client, DAY)).toBeNull();
    expect(s.calls).toEqual([]);
  });
  it('ليلاً ورصد أمس لم يكتمل في إحدى الحلقات: أمس', async () => {
    const s = server({ boards: { a: { students: [done] }, b: { students: [open] } } });
    expect(await sessionDay(s.client, NIGHT)).toBe('2026-12-30');
    expect(s.calls).toContain('list_circle_day:2026-12-30');
  });
  it('اكتمل رصد أمس: اليوم الجديد', async () => expect(await sessionDay(server({ boards: { a: { students: [done] } } }).client, NIGHT)).toBeNull());
  it('لم يبدأ أمس (بلا إقرار حضور): اليوم الجديد', async () => expect(await sessionDay(server({ enabled: false, boards: { a: { students: [open] } } }).client, NIGHT)).toBeNull());
  it('الأسبوعية والمغلقة لا تُبقيان على أمس', async () =>
    expect(await sessionDay(server({ boards: { a: { students: [open], recording_mode: 'weekly' }, b: { students: [open] } }, closed: ['b'] }).client, NIGHT)).toBeNull());
});
