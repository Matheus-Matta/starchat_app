export const ITEMS_PER_PAGE = 25;
export const SEARCH_DEBOUNCE_MS = 300;
// A WhatsApp multi-product message carries at most 30 products.
export const CATALOG_MESSAGE_MAX_PRODUCTS = 30;
// Prices are stored without currency; the catalog sells in Brazilian reais.
export const CATALOG_CURRENCY = 'BRL';

export const PRODUCT_KINDS = { GOODS: 'goods', SERVICES: 'services' };
export const PRODUCT_TYPES = ['simple', 'variable', 'kit', 'service'];
export const SALE_METHODS = ['unit', 'weight', 'fraction'];
export const UNITS = [
  'UN',
  'KG',
  'G',
  'L',
  'ML',
  'M',
  'M2',
  'CX',
  'PCT',
  'PAR',
];

export const RULE_KINDS = ['service', 'essential', 'addon'];
export const RULE_SCOPES = ['category', 'product'];
export const FREIGHT_KINDS = ['zip_range', 'distance'];
// Variant details beyond price and stock; empty inputs go to the server as null.
export const VARIANT_DETAIL_NUMBERS = [
  'compare_at_price',
  'cost',
  'weight',
  'length',
  'width',
  'height',
  'min_stock',
];
export const VARIANT_DETAIL_DATES = [
  'promotion_starts_at',
  'promotion_ends_at',
];
export const PAYMENT_DISCOUNT_KINDS = ['percent', 'price'];
export const SHIPMENT_STATUSES = [
  'pending',
  'in_transit',
  'delivered',
  'returned',
];
export const COUPON_DISCOUNT_TYPES = [
  'percentage',
  'fixed_amount',
  'free_shipping',
];
export const COUPON_PRODUCT_SCOPES = ['all', 'products', 'categories'];
// Day numbers as the server keeps them: 0 is Sunday.
export const WEEKDAYS = [0, 1, 2, 3, 4, 5, 6];

// Replaced by each variant SKU in the Meta catalog product URL.
export const SKU_PLACEHOLDER = '{sku}';

export const IMPORT_TEMPLATE_URL =
  '/downloads/import-catalog-products-sample.csv';
export const IMPORT_ACCEPTED_FILES = '.csv,.xlsx,.xls';

export const ORDER_OVERALL_STATUSES = [
  'open',
  'awaiting_payment',
  'awaiting_picking',
  'ready',
  'in_transit',
  'completed',
  'cancelled',
];
// Who placed the order: someone of the team or Cosmos.
export const ORDER_SOURCE_ICONS = {
  agent: 'i-lucide-user',
  ai: 'i-lucide-sparkles',
};

export const ORDER_STATUS_COLORS = {
  open: 'bg-n-blue-3 text-n-blue-11',
  awaiting_payment: 'bg-n-amber-3 text-n-amber-11',
  awaiting_picking: 'bg-n-amber-3 text-n-amber-11',
  ready: 'bg-n-iris-3 text-n-iris-11',
  in_transit: 'bg-n-iris-3 text-n-iris-11',
  completed: 'bg-n-teal-3 text-n-teal-11',
  cancelled: 'bg-n-slate-3 text-n-slate-11',
  // Payment
  pending: 'bg-n-amber-3 text-n-amber-11',
  partial: 'bg-n-amber-3 text-n-amber-11',
  paid: 'bg-n-teal-3 text-n-teal-11',
};

// The point-of-sale payment methods, as the server lists them.
export const PAYMENT_METHODS = [
  { value: 'pix', icon: 'i-lucide-qr-code' },
  { value: 'cash', icon: 'i-lucide-banknote' },
  { value: 'credit_card', icon: 'i-lucide-credit-card' },
  { value: 'debit_card', icon: 'i-lucide-credit-card' },
  { value: 'bank_slip', icon: 'i-lucide-barcode' },
  { value: 'bank_transfer', icon: 'i-lucide-landmark' },
  { value: 'voucher', icon: 'i-lucide-ticket' },
  { value: 'other', icon: 'i-lucide-wallet' },
];

// Receipts and documents attached to an order.
export const ORDER_ATTACHMENT_ACCEPT = 'image/*,application/pdf';

// The payment options customers choose in conversations, as the server lists them.
export const PAYMENT_OPTION_ICONS = {
  pix: 'i-lucide-qr-code',
  credit_card: 'i-lucide-credit-card',
  on_delivery: 'i-lucide-truck',
};
export const CHECKOUT_PAYMENT_OPTIONS = ['pix', 'credit_card'];
// A WhatsApp reply button holds at most 20 characters.
export const PAYMENT_OPTION_LABEL_LIMIT = 20;
export const MAX_CARD_INSTALLMENTS = 12;
