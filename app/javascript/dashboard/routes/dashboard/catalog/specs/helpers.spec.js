import { formatPrice } from '../helpers';

describe('catalog helpers', () => {
  it('formats prices with two decimals and leaves empty prices blank', () => {
    expect(formatPrice('1800.5')).toMatch(/1.?800[.,]50/);
    expect(formatPrice(null)).toBe('');
    expect(formatPrice('')).toBe('');
  });
});
