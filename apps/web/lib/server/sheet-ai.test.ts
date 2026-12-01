import { describe, expect, it } from 'vitest';
import { acceptValue, parseModelOutput, suggestCells, userPrompt, type AiCell } from './sheet-ai';

const cells: AiCell[] = [
  { id: '14:from', column: 'range', text: 'صقحة٤' },
  { id: '11:to', column: 'range', text: 'البقيرررة 188' },
  { id: '13:program', column: 'program', text: 'حفظ القران' },
];

describe('اقتراح قراءة الخلايا (D225 م-3)', () => {
  it('لا يُرسل إلا المعرّف ونوع العمود والنص', () => {
    expect(JSON.parse(userPrompt(cells))).toEqual({ cells: cells.map(({ id, column, text }) => ({ id, column, text })) });
  });

  it('يُقبل ما يقرؤه المحلل سليماً فقط', () => {
    expect(acceptValue(cells[1]!, 'البقرة 188')).toBe('البقرة 188');
    expect(acceptValue(cells[1]!, 'البقرة 999')).toBeNull();
    expect(acceptValue(cells[1]!, 'سورة لا وجود لها 3')).toBeNull();
    expect(acceptValue(cells[0]!, 'صفحة 4')).toBe('صفحة 4');
    expect(acceptValue(cells[2]!, 'hifz')).toBe('hifz');
    expect(acceptValue(cells[2]!, 'memorization')).toBeNull();
    expect(acceptValue(cells[2]!, null)).toBeNull();
  });

  it('يقرأ JSON من رد النموذج ولو أحاط به نص، ويتجاهل المعرّفات الغريبة', () => {
    const text = 'Here you go:\n{"results":[{"id":"11:to","value":"البقرة 188"},{"id":"x","value":"البقرة 1"},{"id":"14:from","value":null}]}';
    expect(parseModelOutput(text, cells, 'm:free')).toEqual([{ id: '11:to', value: 'البقرة 188', model: 'm:free' }]);
    expect(parseModelOutput('لا JSON', cells, 'm')).toEqual([]);
  });

  it('المجاني أولاً، والاحتياطي المدفوع لما لم يُقرأ فقط', async () => {
    const asked: { model: string; ids: string[] }[] = [];
    const out = await suggestCells(cells, {
      model: 'free/m:free',
      fallback: 'paid/m',
      consume: async () => null,
      chat: async (model, _s, user) => {
        const ids = (JSON.parse(user) as { cells: { id: string }[] }).cells.map((c) => c.id);
        asked.push({ model, ids });
        const results = model === 'free/m:free' ? [{ id: '11:to', value: 'البقرة 188' }] : [{ id: '14:from', value: 'صفحة 4' }, { id: '13:program', value: 'hifz' }];
        return { ok: true, text: JSON.stringify({ results }) };
      },
    });
    expect(asked).toEqual([{ model: 'free/m:free', ids: ['14:from', '11:to', '13:program'] }, { model: 'paid/m', ids: ['14:from', '13:program'] }]);
    expect(out.suggestions.map((s) => [s.id, s.model])).toEqual([['11:to', 'free/m:free'], ['14:from', 'paid/m'], ['13:program', 'paid/m']]);
  });

  it('بلا احتياطي لا طلب مدفوع؛ والحد الشهري يوقف الطلب', async () => {
    let calls = 0;
    const r = await suggestCells(cells, { model: 'f:free', fallback: null, consume: async () => null, chat: async () => (calls++, { ok: true, text: '{"results":[]}' }) });
    expect(calls).toBe(1);
    expect(r.suggestions).toEqual([]);
    const stopped = await suggestCells(cells, { model: 'f:free', fallback: 'p', consume: async () => 'بلغ الحد', chat: async () => (calls++, { ok: true, text: '' }) });
    expect(stopped).toEqual({ suggestions: [], errors: ['بلغ الحد'] });
    expect(calls).toBe(1);
  });
  it('سياق الصف: يُرسل بلا اسم، ولا يُقبل رقم غير مكتوب في الصف إلا 1 للبداية وآخر السورة للنهاية', () => {
    const context = { program: 'تحفيظ', from: 'المزمل', to: 'المزمل 20', pages: '1.5' };
    const from: AiCell = { id: '61:from', column: 'range', text: 'المزمل', reason: 'تنبيه', context };
    const to: AiCell = { id: '61:to', column: 'range', text: 'الناس', reason: 'بلا آية', context };
    expect(JSON.parse(userPrompt([from])).cells[0]).toEqual({ id: '61:from', column: 'range', text: 'المزمل', reason: 'تنبيه', context });
    expect(acceptValue(from, 'المزمل 1')).toBe('المزمل 1');
    expect(acceptValue(from, 'المزمل 20')).toBe('المزمل 20');
    expect(acceptValue(from, 'المزمل 7')).toBeNull();
    expect(acceptValue(to, 'الناس 6')).toBe('الناس 6');
    expect(acceptValue(to, 'الناس 3')).toBeNull();
    const out = parseModelOutput('{"results":[{"id":"61:from","value":"المزمل 1","why":"البداية من أول السورة"}]}', [from], 'm');
    expect(out).toEqual([{ id: '61:from', value: 'المزمل 1', model: 'm', why: 'البداية من أول السورة' }]);
  });
});
