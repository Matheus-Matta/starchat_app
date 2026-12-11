import { format } from 'date-fns';
import { CATALOG_CURRENCY } from './constants';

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

// A CEP's 8 digits as 01001-000.
export const formatZip = zip =>
  zip ? String(zip).replace(/^(\d{5})(\d{3})$/, '$1-$2') : '';

export const formatDateTime = (value, locale) =>
  new Date(value).toLocaleString(locale.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'short',
  });

// datetime-local inputs work in the agent's time; the server keeps UTC.
export const toDateTimeInput = value =>
  value ? format(new Date(value), "yyyy-MM-dd'T'HH:mm") : '';
export const fromDateTimeInput = value =>
  value ? new Date(value).toISOString() : null;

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

// What a suggestion rule reaches, in words: its products, or its categories and price range.
export const ruleAppliesTo = (rule, t) => {
  if (rule.scope === 'product') {
    return t('CATALOG.RULES.APPLIES.PRODUCTS', {
      names: rule.products.map(product => product.name).join(', '),
    });
  }
  const parts = [
    rule.categories.length
      ? t('CATALOG.RULES.APPLIES.CATEGORIES', {
          names: rule.categories.map(category => category.name).join(', '),
        })
      : t('CATALOG.RULES.APPLIES.ANY_CATEGORY'),
  ];
  if (rule.price_min !== null) {
    parts.push(
      t('CATALOG.RULES.APPLIES.PRICE_FROM', {
        value: formatPrice(rule.price_min),
      })
    );
  }
  if (rule.price_max !== null) {
    parts.push(
      t('CATALOG.RULES.APPLIES.PRICE_UP_TO', {
        value: formatPrice(rule.price_max),
      })
    );
  }
  return parts.join(' · ');
};
