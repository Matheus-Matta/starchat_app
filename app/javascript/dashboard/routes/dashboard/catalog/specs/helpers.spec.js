import { formatOptions, formatPrice, parseOptions } from '../helpers';

describe('catalog helpers', () => {
  it('turns variant options into the spreadsheet format and back', () => {
    const options = { Color: 'Blue', Size: 'M' };

    expect(formatOptions(options)).toBe('Color=Blue; Size=M');
    expect(parseOptions('Color=Blue; Size=M')).toEqual(options);
  });

  it('ignores incomplete option pairs', () => {
    expect(parseOptions('Color=Blue;=M; Size= ;Material')).toEqual({
      Color: 'Blue',
    });
    expect(formatOptions(null)).toBe('');
  });

  it('formats prices with two decimals and leaves empty prices blank', () => {
    expect(formatPrice('1800.5')).toMatch(/1.?800[.,]50/);
    expect(formatPrice(null)).toBe('');
    expect(formatPrice('')).toBe('');
  });
});
