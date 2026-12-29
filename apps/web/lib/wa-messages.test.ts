import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { FIELDS, FIELD_LABEL, MISSED_STATES, agoLabel, autoSelected, messagesCount, outcomeText, recentlyReminded, remindedLabel, templatesFor, textProblem, waLink, type MissedTeacher, type WaTemplate } from './wa-messages';

const sql = readFileSync(resolve(__dirname, '../../../supabase/migrations/20261230000201_whatsapp_messages.sql'), 'utf8');
const t = (body: string, code: string | null = null): WaTemplate => ({ id: body, code, title: 'ق', body, updated_by: null });
const base = { queued: 0, rejected: 0, failed: 0, unconfirmed: 0, no_phone: 0, duplicate: false, error: null };

describe('رسائل الواتساب (spec/131)', () => {
  it('الخانات تطابق ما تقبله القاعدة، ولكل خانة اسم', () => {
    const list = (re: RegExp) => [...(sql.match(re)?.[1] ?? '').matchAll(/'([^']+)'/g)].map((m) => m[1]);
    expect(FIELDS.staff).toEqual(list(/v_allowed text\[\] := array\[([^\]]+)\]/));
    expect(FIELDS.unrecorded).toEqual([...FIELDS.staff, 'الحلقة', ...list(/'template'\) then array\[('التفاصيل'[^\]]+)\]/)]);
    expect(FIELDS.template.every((f) => FIELD_LABEL[f])).toBe(true);
  });
  it('يمنع الفراغ والخانة التي لا تصلح والنص الناقص', () => {
    expect(textProblem(' ', 'staff')).toBe('اكتب نص الرسالة');
    expect(textProblem('مرحباً {الحلقة}', 'staff')).toContain('{الحلقة}');
    expect(textProblem('مرحباً {الحلقة}', 'guardians')).toBeNull();
    expect(textProblem('يوم …', 'staff')).toContain('أكمل الفراغات');
    expect(textProblem('يوم …', 'template')).toBeNull();
  });
  it('قالب الرصد لمن لم يرصد وحدهم', () => {
    const list = [t('{التفاصيل}', 'recording_reminder'), t('{الاسم}'), t('{الحلقة}')];
    expect(templatesFor(list, 'unrecorded')).toHaveLength(3);
    expect(templatesFor(list, 'staff').map((x) => x.body)).toEqual(['{الاسم}']);
    expect(templatesFor(list, 'guardians').map((x) => x.body)).toEqual(['{الاسم}', '{الحلقة}']);
  });
  it('العدد والتذكير بالعربية', () => {
    expect([1, 2, 5, 12].map(messagesCount)).toEqual(['رسالة واحدة', 'رسالتين', '5 رسائل', '12 رسالة']);
    const now = Date.parse('2026-12-29T12:00:00Z');
    expect(remindedLabel('2026-12-29T08:00:00Z', now)).toBe('ذُكِّر اليوم');
    expect(remindedLabel('2026-12-28T20:00:00Z', now)).toBe('ذُكِّر أمس');
    expect(recentlyReminded('2026-12-28T20:00:00Z', now)).toBe(true);
    expect(recentlyReminded('2026-12-27T20:00:00Z', now)).toBe(false);
  });
  it('حالات «من لم يرصد» هي حالات القاعدة، وكل حالة لها عنوان', () => {
    const states = readFileSync(resolve(__dirname, '../../../supabase/migrations/20261230000301_wa_unrecorded_states.sql'), 'utf8');
    const inSql = new Set([...states.matchAll(/(?:then|else) '([a-z_]+)'/g)].map((m) => m[1]));
    expect(new Set(MISSED_STATES.map((s) => s.key))).toEqual(inSql);
    expect(agoLabel('2026-12-24T12:00:00Z', Date.parse('2026-12-29T12:00:00Z'))).toBe('قبل 5 أيام');
  });
  it('التحديد التلقائي: المعروض وحده، بلا من ذُكِّر اليوم ولا من لا يُعرف ما فاته', () => {
    const now = Date.parse('2026-12-29T12:00:00Z');
    const m = (user_id: string, state: MissedTeacher['state'], center = 'أ', reminded_at: string | null = null): MissedTeacher =>
      ({ user_id, name: user_id, details: '', centers: [center], kinds: ['hifz'], state, last_seen: null, has_phone: true, reminded_at });
    const list = [m('1', 'never'), m('2', 'partial', 'ب'), m('3', 'partial'), m('4', 'partial', 'أ', '2026-12-29T08:00:00Z'), m('5', 'no_schedule')];
    expect([...autoSelected(list, '', '', now)]).toEqual(['1', '2', '3']);
    expect([...autoSelected(list, 'partial', '', now)]).toEqual(['2', '3']);
    expect([...autoSelected(list, 'partial', 'أ', now)]).toEqual(['3']);
    expect([...autoSelected(list, 'no_schedule', '', now)]).toEqual([]);
  });
  it('نتيجة الإرسال لا تقول «خرجت» لما لم يخرج', () => {
    expect(outcomeText({ ...base, queued: 5 })).toEqual({ ok: true, text: 'خرجت 5 رسائل' });
    expect(outcomeText({ ...base, failed: 3, error: 'الرقم مفصول' })).toEqual({ ok: false, text: 'لم تُرسل 3: الرقم مفصول' });
    expect(outcomeText({ ...base, unconfirmed: 2 }).ok).toBe(false);
    expect(outcomeText({ ...base, duplicate: true })).toMatchObject({ ok: false, text: expect.stringContaining('لم تُرسل مرة ثانية') });
    expect(outcomeText({ ...base, skipped: 1 }).text).toContain('لم تعد قابلة للإعادة');
  });
  it('رابط واتساب اليدوي', () => expect(waLink('+970590000001', 'أ ب')).toBe(`https://wa.me/970590000001?text=${encodeURIComponent('أ ب')}`));
});
