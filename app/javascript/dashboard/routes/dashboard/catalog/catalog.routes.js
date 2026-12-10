import { frontendURL } from '../../../helper/URLHelper';
import { FEATURE_FLAGS } from '../../../featureFlags';
import { PRODUCT_KINDS } from './constants';
import ProductsIndex from './pages/ProductsIndex.vue';
import ProductEdit from './pages/ProductEdit.vue';
import CategoriesIndex from './pages/CategoriesIndex.vue';
import BrandsIndex from './pages/BrandsIndex.vue';
import RulesIndex from './pages/RulesIndex.vue';
import ImportsIndex from './pages/ImportsIndex.vue';
import WhatsappIndex from './pages/WhatsappIndex.vue';
import PaymentsIndex from './pages/PaymentsIndex.vue';
import FreightTablesIndex from './pages/FreightTablesIndex.vue';
import CouponsIndex from './pages/CouponsIndex.vue';
import OrdersIndex from './pages/OrdersIndex.vue';
import OrderShow from './pages/OrderShow.vue';

// Agents browse the catalog to sell; only administrators change it.
const readMeta = {
  featureFlag: FEATURE_FLAGS.CATALOG,
  permissions: ['administrator', 'agent'],
};
const manageMeta = {
  featureFlag: FEATURE_FLAGS.CATALOG,
  permissions: ['administrator'],
};

const catalogURL = path => frontendURL(`accounts/:accountId/catalog/${path}`);

export const routes = [
  {
    path: catalogURL('orders'),
    name: 'catalog_orders_index',
    component: OrdersIndex,
    meta: readMeta,
  },
  {
    path: catalogURL('orders/:orderId'),
    name: 'catalog_order_show',
    component: OrderShow,
    props: true,
    meta: readMeta,
  },
  {
    path: catalogURL('products'),
    name: 'catalog_products_index',
    component: ProductsIndex,
    props: { kind: PRODUCT_KINDS.GOODS },
    meta: readMeta,
  },
  {
    path: catalogURL('services'),
    name: 'catalog_services_index',
    component: ProductsIndex,
    props: { kind: PRODUCT_KINDS.SERVICES },
    meta: readMeta,
  },
  {
    path: catalogURL('products/new'),
    name: 'catalog_product_new',
    component: ProductEdit,
    meta: manageMeta,
  },
  {
    path: catalogURL('products/:productId'),
    name: 'catalog_product_edit',
    component: ProductEdit,
    props: true,
    meta: manageMeta,
  },
  {
    path: catalogURL('categories'),
    name: 'catalog_categories_index',
    component: CategoriesIndex,
    meta: manageMeta,
  },
  {
    path: catalogURL('brands'),
    name: 'catalog_brands_index',
    component: BrandsIndex,
    meta: manageMeta,
  },
  {
    path: catalogURL('rules'),
    name: 'catalog_rules_index',
    component: RulesIndex,
    meta: manageMeta,
  },
  {
    path: catalogURL('imports'),
    name: 'catalog_imports_index',
    component: ImportsIndex,
    meta: manageMeta,
  },
  {
    path: catalogURL('freight'),
    name: 'catalog_freight_index',
    component: FreightTablesIndex,
    meta: manageMeta,
  },
  {
    path: catalogURL('coupons'),
    name: 'catalog_coupons_index',
    component: CouponsIndex,
    meta: manageMeta,
  },
  {
    path: catalogURL('payments'),
    name: 'catalog_payments_index',
    component: PaymentsIndex,
    meta: manageMeta,
  },
  {
    path: catalogURL('whatsapp'),
    name: 'catalog_whatsapp_index',
    component: WhatsappIndex,
    meta: manageMeta,
  },
];
