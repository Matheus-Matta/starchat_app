import { OPTIONS_SEPARATOR, CATALOG_CURRENCY } from './constants';

const priceFormatter = new Intl.NumberFormat(undefined, {
  minimumFractionDigits: 2,
  maximumFractionDigits: 2,
});

export const formatPrice = value =>
  value === null || value === undefined || value === ''
    ? ''
    : priceFormatter.format(Number(value));

// A price with the currency symbol, written as the active language writes it ("R$ 10,00", "R$10.00").
export const formatCurrency = (value, locale) =>
  value === null || value === undefined || value === ''
    ? ''
    : new Intl.NumberFormat(locale.replace('_', '-'), {
        style: 'currency',
        currency: CATALOG_CURRENCY,
      }).format(Number(value));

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

// A CEP's 8 digits as 01001-000.
export const formatZip = zip =>
  zip ? String(zip).replace(/^(\d{5})(\d{3})$/, '$1-$2') : '';

export const formatDateTime = (value, locale) =>
  new Date(value).toLocaleString(locale.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'short',
  });

export const formatAddress = address =>
  [
    [address.street, address.number].filter(Boolean).join(', '),
    address.complement,
    address.district,
    [address.city, address.state].filter(Boolean).join('/'),
    formatZip(address.zip_code),
  ]
    .filter(Boolean)
    .join(' - ');
