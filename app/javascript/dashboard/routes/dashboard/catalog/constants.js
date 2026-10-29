export const ITEMS_PER_PAGE = 25;
export const SEARCH_DEBOUNCE_MS = 300;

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

// Replaced by each variant SKU in the Meta catalog product URL.
export const SKU_PLACEHOLDER = '{sku}';

export const IMPORT_TEMPLATE_URL =
  '/downloads/import-catalog-products-sample.csv';
export const IMPORT_ACCEPTED_FILES = '.csv,.xlsx,.xls';

// "Color=Blue; Size=M" <-> { Color: 'Blue', Size: 'M' }, the same format as the spreadsheet.
export const OPTIONS_SEPARATOR = ';';
