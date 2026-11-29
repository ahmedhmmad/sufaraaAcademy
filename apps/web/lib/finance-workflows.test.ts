import { describe, expect, it } from 'vitest';
import { financeMoney, sumFinanceAmounts } from './finance-workflows';

describe('finance display amounts', () => {
  it('rounds a shortage for display without changing the allocation plan', () => {
    const shortfall = { ILS: '669.693428524476418281081673', USD: '0', EGP: '3.995' };
    expect(financeMoney(shortfall.ILS, 'ILS')).toBe('669.69 ILS');
    expect(financeMoney(shortfall.EGP, 'EGP')).toBe('4.00 EGP');
    expect(financeMoney(shortfall.USD, 'USD')).toBe('0.00 USD');
    expect(shortfall.ILS).toBe('669.693428524476418281081673');
  });

  it('shows a positive shortage below one displayed cent', () => {
    expect(financeMoney('0.000000000023', 'ILS')).toBe('< 0.01 ILS');
  });

  it('formats the sum of all per-fund coverage at full precision before rounding', () => {
    const covered = sumFinanceAmounts([['ILS', '1000.00'], ['ILS', '30.306571475523581718918327'], ['EGP', '20.10']]);
    expect(covered).toEqual({ ILS: '1030.306571475523581718918327', EGP: '20.1' });
    expect(financeMoney(covered.ILS!, 'ILS')).toBe('1030.31 ILS');
  });

  it('adds accounting amounts exactly and keeps currencies separate', () => {
    expect(sumFinanceAmounts([['ILS', '9999999999999999.99'], ['ILS', '0.02'], ['USD', 0.1],
      ['USD', 0.2], ['EGP', '-3.125'], ['EGP', '1.5']])).toEqual({
      ILS: '10000000000000000.01', USD: '0.3', EGP: '-1.625',
    });
  });
});