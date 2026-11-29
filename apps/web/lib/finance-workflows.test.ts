import { describe, expect, it } from 'vitest';
import { financeShortfall, sumFinanceAmounts } from './finance-workflows';

describe('finance display amounts', () => {
  it('rounds a shortage for display without changing the allocation plan', () => {
    const shortfall = { ILS: '669.693428524476418281081673', USD: '0', EGP: '3.995' };
    expect(financeShortfall(shortfall)).toBe('669.69 ILS · 4.00 EGP');
    expect(shortfall.ILS).toBe('669.693428524476418281081673');
  });

  it('shows a positive shortage below one displayed cent', () => {
    expect(financeShortfall({ ILS: '0.000000000023', USD: '-1' })).toBe('< 0.01 ILS');
  });

  it('adds accounting amounts exactly and keeps currencies separate', () => {
    expect(sumFinanceAmounts([['ILS', '9999999999999999.99'], ['ILS', '0.02'], ['USD', 0.1],
      ['USD', 0.2], ['EGP', '-3.125'], ['EGP', '1.5']])).toEqual({
      ILS: '10000000000000000.01', USD: '0.3', EGP: '-1.625',
    });
  });
});