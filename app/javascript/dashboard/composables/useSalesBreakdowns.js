import { useI18n } from 'vue-i18n';
import { formatCurrency } from 'dashboard/routes/dashboard/catalog/helpers';

// The breakdowns of the catalog sales report, shared by the report and the page that lists
// one of them whole. `name` is the key in the report payload and the route param.
const NO_VALUE = 'none';

export const SALES_BREAKDOWN_NAMES = [
  'by_category',
  'top_products',
  'by_seller',
  'by_inbox',
  'by_payment_method',
  'received_by_method',
  'by_source',
  'by_status',
  'by_delivery',
  'by_city',
];

export function useSalesBreakdowns() {
  const { t, locale } = useI18n();

  const money = value => formatCurrency(value, locale.value);
  const number = value =>
    Number(value).toLocaleString(locale.value.replace('_', '-'));

  const noValue = key => t(`SALES_REPORTS.NO_VALUE.${key}`);
  const named = key => row =>
    row.key === NO_VALUE ? noValue(key) : row.name || row.key;
  const translated = (key, path) => row =>
    row.key === NO_VALUE ? noValue(key) : t(`${path}.${row.key}`);
  const productLabel = row =>
    row.kind === 'product'
      ? `${row.name} · ${row.sku}`
      : `${row.name} · ${t(`CATALOG.RULE_KINDS.${row.kind}`)}`;

  const ordersText = row => t('SALES_REPORTS.ROW.ORDERS', Number(row.orders));
  const ticketText = row =>
    t('SALES_REPORTS.ROW.TICKET', { value: money(row.average_ticket) });
  const unitsText = row => t('SALES_REPORTS.ROW.UNITS', Number(row.units));
  const shareText = row =>
    t('SALES_REPORTS.ROW.SHARE', { value: number(row.share) });
  const details =
    (...parts) =>
    row =>
      parts.map(part => part(row)).join(' · ');
  const sales = details(ordersText, ticketText, shareText);

  // Payments come as { payments, amount }: read them as orders and revenue like the others.
  const asSales = row =>
    row.payments === undefined
      ? row
      : { key: row.key, orders: row.payments, revenue: row.amount };

  // Columns: what the full table shows besides orders and revenue.
  const BREAKDOWNS = {
    by_category: {
      title: 'CATEGORIES',
      labelOf: named('CATEGORY'),
      detailOf: details(ordersText, unitsText, ticketText),
      columns: { units: true, ticket: true, share: true },
    },
    top_products: {
      title: 'PRODUCTS',
      labelOf: productLabel,
      detailOf: details(ordersText, unitsText, shareText),
      columns: { units: true, share: true },
    },
    by_seller: {
      title: 'SELLERS',
      labelOf: named('SELLER'),
      detailOf: sales,
      columns: { ticket: true, share: true },
    },
    by_inbox: {
      title: 'INBOXES',
      labelOf: named('INBOX'),
      detailOf: sales,
      columns: { ticket: true, share: true },
    },
    by_payment_method: {
      title: 'PAYMENT_METHODS',
      labelOf: translated('PAYMENT_METHOD', 'CATALOG.PAYMENT_METHODS'),
      detailOf: sales,
      columns: { ticket: true, share: true },
    },
    received_by_method: {
      title: 'RECEIVED',
      labelOf: translated('PAYMENT_METHOD', 'CATALOG.PAYMENT_METHODS'),
      detailOf: row => t('SALES_REPORTS.ROW.PAYMENTS', Number(row.orders)),
      columns: { countLabel: 'SALES_REPORTS.TABLE.PAYMENTS' },
    },
    by_source: {
      title: 'SOURCES',
      labelOf: translated('SOURCE', 'SALES_REPORTS.SOURCES'),
      detailOf: sales,
      columns: { ticket: true, share: true },
    },
    by_status: {
      title: 'STATUSES',
      labelOf: translated('STATUS', 'CATALOG.ORDERS.OVERALL_STATUSES'),
      detailOf: ordersText,
      columns: {},
    },
    by_delivery: {
      title: 'DELIVERY',
      labelOf: named('DELIVERY'),
      detailOf: sales,
      columns: { ticket: true, share: true },
    },
    by_city: {
      title: 'CITIES',
      labelOf: named('CITY'),
      detailOf: sales,
      columns: { ticket: true, share: true },
    },
  };

  const breakdownOf = name => ({
    name,
    ...BREAKDOWNS[name],
    titleText: t(`SALES_REPORTS.BREAKDOWNS.${BREAKDOWNS[name].title}`),
  });

  return { breakdownOf, asSales, money, number };
}
