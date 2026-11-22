// موعد الحلقة القادمة في شاشة المعلم (D149، spec/62): أقرب موعد ساري غير ملغى خلال 14 يوماً، بتوقيت مركز الحلقة.

export interface SessionSlot {
  circle_id: string;
  weekday: number; // 1 الاثنين … 7 الأحد
  valid_from: string;
  valid_to: string | null;
  start_time: string | null;
  end_time: string | null;
}

export interface NextSession {
  inDays: number;
  date: string;
  time: string | null; // HH:MM
}

function localNow(now: Date, timezone: string) {
  const p = Object.fromEntries(
    new Intl.DateTimeFormat('en-GB', { timeZone: timezone, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
      .formatToParts(now)
      .map((x) => [x.type, x.value]),
  );
  return { date: `${p.year}-${p.month}-${p.day}`, time: `${p.hour}:${p.minute}` };
}

export function nextSession(slots: SessionSlot[], cancelled: { circle_id: string; work_date: string }[], timezones: Map<string, string>, now: Date): NextSession | null {
  const off = new Set(cancelled.map((c) => `${c.circle_id}|${c.work_date}`));
  let best: NextSession | null = null;
  for (const s of slots) {
    const local = localNow(now, timezones.get(s.circle_id) ?? 'UTC');
    const start = s.start_time?.slice(0, 5) ?? null;
    const end = s.end_time?.slice(0, 5) ?? null;
    for (let inDays = 0; inDays <= 14; inDays++) {
      const d = new Date(`${local.date}T00:00:00Z`);
      d.setUTCDate(d.getUTCDate() + inDays);
      if (((d.getUTCDay() + 6) % 7) + 1 !== s.weekday) continue;
      const date = d.toISOString().slice(0, 10);
      if (date < s.valid_from || (s.valid_to && date > s.valid_to) || off.has(`${s.circle_id}|${date}`)) continue;
      if (inDays === 0 && start) {
        // موعد يمتد بعد منتصف الليل يبقى حتى آخر اليوم
        const until = !end ? start : end > start ? end : '24:00';
        if (local.time > until) continue;
      }
      if (!best || date < best.date || (date === best.date && (start ?? '99') < (best.time ?? '99'))) best = { inDays, date, time: start };
      break;
    }
  }
  return best;
}

/** «اليوم، 9:30 مساءً» · «غداً، 4:00 مساءً» · «الثلاثاء» */
export function sessionLabel(s: NextSession): string {
  const day =
    s.inDays === 0 ? 'اليوم' : s.inDays === 1 ? 'غداً' : new Date(`${s.date}T00:00:00Z`).toLocaleDateString('ar-EG', { weekday: 'long', timeZone: 'UTC' });
  if (!s.time) return day;
  const h = Number(s.time.slice(0, 2));
  return `${day}، ${h % 12 || 12}:${s.time.slice(3)} ${h < 12 ? 'صباحاً' : 'مساءً'}`;
}
