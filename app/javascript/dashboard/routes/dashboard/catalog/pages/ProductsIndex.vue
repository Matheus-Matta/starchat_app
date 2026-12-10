<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogStatusBadge from 'dashboard/components-next/Catalog/CatalogStatusBadge.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';
import {
  ITEMS_PER_PAGE,
  PRODUCT_KINDS,
  SEARCH_DEBOUNCE_MS,
} from '../constants';
import { formatPrice } from '../helpers';
import ServiceGroupsDialog from '../components/ServiceGroupsDialog.vue';

const props = defineProps({
  kind: { type: String, required: true },
});

const { t } = useI18n();
const router = useRouter();
const { isAdmin } = useAdmin();
const serviceGroupsDialogRef = ref(null);

const products = ref([]);
const totalCount = ref(0);
const currentPage = ref(1);
const search = ref('');
const isLoading = ref(false);

const isServices = computed(() => props.kind === PRODUCT_KINDS.SERVICES);
const headers = computed(() =>
  [
    t('CATALOG.PRODUCTS.TABLE.PRODUCT'),
    t('CATALOG.PRODUCTS.TABLE.CATEGORY'),
    t('CATALOG.PRODUCTS.TABLE.PRICE'),
    !isServices.value && t('CATALOG.PRODUCTS.TABLE.STOCK'),
    t('CATALOG.PRODUCTS.TABLE.STATUS'),
  ].filter(Boolean)
);

const defaultVariant = product =>
  product.variants.find(variant => variant.is_default) || product.variants[0];

const fetchProducts = async () => {
  isLoading.value = true;
  try {
    const { data } = await CatalogProductsAPI.get({
      kind: props.kind,
      q: search.value || undefined,
      page: currentPage.value,
    });
    products.value = data.payload;
    totalCount.value = data.meta.total_count;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const debouncedFetch = useDebounceFn(() => {
  currentPage.value = 1;
  fetchProducts();
}, SEARCH_DEBOUNCE_MS);

const openProduct = product => {
  if (!isAdmin.value) return;
  router.push({
    name: 'catalog_product_edit',
    params: { productId: product.id },
  });
};

const newProduct = () =>
  router.push({
    name: 'catalog_product_new',
    query: isServices.value ? { kind: PRODUCT_KINDS.SERVICES } : {},
  });

watch(search, debouncedFetch);
watch(currentPage, fetchProducts);
watch(
  () => props.kind,
  () => {
    search.value = '';
    currentPage.value = 1;
    fetchProducts();
  },
  { immediate: true }
);
</script>

<template>
  <CatalogPageLayout
    v-model:search="search"
    v-model:current-page="currentPage"
    :title="
      isServices
        ? t('CATALOG.PRODUCTS.SERVICES_TITLE')
        : t('CATALOG.PRODUCTS.TITLE')
    "
    :description="
      isServices
        ? t('CATALOG.PRODUCTS.SERVICES_DESCRIPTION')
        : t('CATALOG.PRODUCTS.DESCRIPTION')
    "
    :search-placeholder="t('CATALOG.PRODUCTS.SEARCH')"
    :is-loading="isLoading && !products.length"
    :total-items="totalCount"
    :items-per-page="ITEMS_PER_PAGE"
    show-search
    :show-pagination="totalCount > ITEMS_PER_PAGE"
  >
    <template #actions>
      <Button
        v-if="isAdmin && isServices"
        icon="i-lucide-layers"
        :label="t('CATALOG.SERVICE_GROUPS.TITLE')"
        variant="faded"
        size="sm"
        @click="serviceGroupsDialogRef.open()"
      />
      <Button
        v-if="isAdmin"
        icon="i-lucide-plus"
        :label="
          isServices
            ? t('CATALOG.PRODUCTS.NEW_SERVICE')
            : t('CATALOG.PRODUCTS.NEW')
        "
        size="sm"
        @click="newProduct"
      />
    </template>
    <BaseTable
      :headers="headers"
      :items="products"
      :no-data-message="
        isServices
          ? t('CATALOG.PRODUCTS.SERVICES_EMPTY')
          : t('CATALOG.PRODUCTS.EMPTY')
      "
    >
      <template #row="{ items }">
        <BaseTableRow
          v-for="product in items"
          :key="product.id"
          :item="product"
          :class="{ 'cursor-pointer hover:bg-n-alpha-1': isAdmin }"
          @click="openProduct(product)"
        >
          <BaseTableCell>
            <div class="flex items-center gap-3 min-w-0">
              <img
                v-if="product.images.length"
                :src="product.images[0].thumb_url"
                :alt="product.name"
                class="object-cover rounded-md size-10 shrink-0"
              />
              <span
                v-else
                class="flex items-center justify-center rounded-md size-10 shrink-0 bg-n-alpha-2"
              >
                <Icon icon="i-lucide-package" class="size-4 text-n-slate-10" />
              </span>
              <div class="flex flex-col min-w-0">
                <span class="truncate text-n-slate-12">{{ product.name }}</span>
                <span class="truncate text-label-small text-n-slate-10">
                  {{ product.reference || defaultVariant(product)?.sku }}
                </span>
              </div>
            </div>
          </BaseTableCell>
          <BaseTableCell>{{ product.category?.path }}</BaseTableCell>
          <BaseTableCell>
            <div class="flex flex-col">
              <span>
                {{ formatPrice(defaultVariant(product)?.effective_price) }}
              </span>
              <span
                v-if="defaultVariant(product)?.on_sale"
                class="line-through text-label-small text-n-slate-10"
              >
                {{ formatPrice(defaultVariant(product).price) }}
              </span>
            </div>
          </BaseTableCell>
          <BaseTableCell v-if="!isServices">
            <div class="flex items-center gap-2">
              <span>
                {{
                  product.stock_quantity === null
                    ? t('CATALOG.COMMON.NOT_TRACKED')
                    : Number(product.stock_quantity)
                }}
              </span>
              <span
                v-if="product.variants.some(variant => variant.low_stock)"
                class="px-1.5 rounded-full text-label-small bg-n-amber-3 text-n-amber-11"
              >
                {{ t('CATALOG.PRODUCTS.LOW_STOCK') }}
              </span>
            </div>
          </BaseTableCell>
          <BaseTableCell>
            <CatalogStatusBadge :active="product.active" />
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>
    <template #dialogs>
      <ServiceGroupsDialog v-if="isServices" ref="serviceGroupsDialogRef" />
    </template>
  </CatalogPageLayout>
</template>
