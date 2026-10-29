import { OPTIONS_SEPARATOR } from './constants';

const priceFormatter = new Intl.NumberFormat(undefined, {
  minimumFractionDigits: 2,
  maximumFractionDigits: 2,
});

export const formatPrice = value =>
  value === null || value === undefined || value === ''
    ? ''
    : priceFormatter.format(Number(value));

export const formatOptions = options =>
  Object.entries(options || {})
    .map(([key, value]) => `${key}=${value}`)
    .join(`${OPTIONS_SEPARATOR} `);

export const parseOptions = text =>
  Object.fromEntries(
    text
      .split(OPTIONS_SEPARATOR)
      .map(pair => pair.split('=').map(part => part.trim()))
      .filter(([key, value]) => key && value)
  );
