<script setup>
import { ref, computed, watch, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import CatalogCategoriesAPI from 'dashboard/api/catalog/categories';
import CatalogCartsAPI from 'dashboard/api/catalog/carts';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import IntersectionObserver from 'dashboard/components/IntersectionObserver.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import CatalogProductCard from './CatalogProductCard.vue';
import CatalogProductDetails from './CatalogProductDetails.vue';
import {
  PRODUCT_KINDS,
  SEARCH_DEBOUNCE_MS,
  CATALOG_MESSAGE_MAX_PRODUCTS,
} from 'dashboard/routes/dashboard/catalog/constants';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

const props = defineProps({
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const { cart, addItem, sendSummary } = useCatalogCart(
  () => props.conversationId
);

// Starts loading the next page a little before the end of the list comes into view.
const LOAD_MORE_OBSERVER_OPTIONS = { rootMargin: '200px 0px 200px 0px' };
const CATEGORY_SCROLL_STEP = 160;

const query = ref('');
const categoryId = ref(null);
const categories = ref([]);
const categoriesStrip = ref(null);
const productDetailsRef = ref(null);
const products = ref([]);
const page = ref(1);
const totalCount = ref(0);
// A new search or category cancels the page still loading for the previous one.
const { run, isPending: isLoading } = useAbortableRequest();

const hasMore = computed(() => products.value.length < totalCount.value);
const hasCartItems = computed(() => Boolean(cart.value?.items.length));

const fetchProducts = async (nextPage = 1) => {
  try {
    const response = await run(signal =>
      CatalogProductsAPI.get(
        {
          q: query.value || undefined,
          // Services are offered from the cart and the product details, not listed for sale.
          kind: PRODUCT_KINDS.GOODS,
          category_id: categoryId.value || undefined,
          active: true,
          page: nextPage,
        },
        { signal }
      )
    );
    if (!response) return;
    const { data } = response;
    products.value =
      nextPage === 1 ? data.payload : [...products.value, ...data.payload];
    totalCount.value = data.meta.total_count;
    page.value = nextPage;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error));
  }
};

const fetchCategories = async () => {
  const { data } = await CatalogCategoriesAPI.get();
  categories.value = data.payload.filter(
    category => category.active && !category.parent_id
  );
};

// Products without an active variant have nothing to sell.
const visibleProducts = computed(() =>
  products.value.filter(product =>
    product.variants.some(variant => variant.active)
  )
);

const defaultVariantOf = product => {
  const active = product.variants.filter(variant => variant.active);
  return active.find(variant => variant.is_default) || active[0];
};

const scrollCategories = direction =>
  categoriesStrip.value.scrollBy({
    left: direction * CATEGORY_SCROLL_STEP,
    behavior: 'smooth',
  });

const addVariant = async variant => {
  if (await addItem({ variantId: variant.id })) {
    useAlert(t('CATALOG.PANEL.ADDED'));
  }
};

const send = async (request, successMessage) => {
  try {
    await request();
    useAlert(successMessage);
  } catch (error) {
    useAlert(parseAPIErrorResponse(error));
  }
};

const sendVariant = variant =>
  send(
    () => CatalogCartsAPI.sendProducts(props.conversationId, [variant.id]),
    t('CATALOG.CART.PRODUCT_SENT')
  );

// On WhatsApp with a Meta catalog this opens the whole catalog; elsewhere the customer gets
// a list of what the agent is looking at, as far as a message can carry.
const sendCatalog = () =>
  send(
    () =>
      CatalogCartsAPI.sendCatalog(
        props.conversationId,
        visibleProducts.value
          .slice(0, CATALOG_MESSAGE_MAX_PRODUCTS)
          .map(product => defaultVariantOf(product).id)
      ),
    t('CATALOG.PANEL.CATALOG_SENT')
  );

watch(
  query,
  useDebounceFn(() => fetchProducts(), SEARCH_DEBOUNCE_MS)
);
watch(categoryId, () => fetchProducts());
onMounted(() => {
  fetchProducts();
  fetchCategories();
});
</script>

<template>
  <div class="flex flex-col h-full min-h-0">
    <div class="flex flex-col gap-2 px-4 pt-3 pb-2">
      <form class="flex gap-2" @submit.prevent="fetchProducts()">
        <Input
          v-model="query"
          type="search"
          class="flex-1"
          :placeholder="t('CATALOG.PANEL.SEARCH')"
        />
        <Button
          type="submit"
          icon="i-lucide-search"
          :aria-label="t('CATALOG.PANEL.SEARCH')"
        />
      </form>
      <div class="flex items-center gap-1">
        <Button
          icon="i-lucide-chevron-left"
          variant="ghost"
          color="slate"
          size="xs"
          class="shrink-0"
          :aria-label="t('CATALOG.PANEL.SCROLL_BACK')"
          @click="scrollCategories(-1)"
        />
        <div
          ref="categoriesStrip"
          class="flex flex-1 min-w-0 gap-4 overflow-x-auto [scrollbar-width:none]"
        >
          <button
            v-for="category in [
              { id: null, name: t('CATALOG.PANEL.ALL') },
              ...categories,
            ]"
            :key="category.id ?? 'all'"
            type="button"
            class="relative py-1.5 shrink-0 text-body-main whitespace-nowrap"
            :class="
              categoryId === category.id
                ? 'text-n-slate-12'
                : 'text-n-slate-11 hover:text-n-slate-12'
            "
            @click="categoryId = category.id"
          >
            {{ category.name }}
            <span
              v-if="categoryId === category.id"
              class="absolute inset-x-0 bottom-0 h-0.5 rounded-full bg-n-brand"
            />
          </button>
        </div>
        <Button
          icon="i-lucide-chevron-right"
          variant="ghost"
          color="slate"
          size="xs"
          class="shrink-0"
          :aria-label="t('CATALOG.PANEL.SCROLL_FORWARD')"
          @click="scrollCategories(1)"
        />
      </div>
    </div>

    <div class="flex flex-col flex-1 min-h-0 gap-3 px-4 py-2 overflow-y-auto">
      <p
        v-if="!isLoading && !visibleProducts.length"
        class="text-body-main text-n-slate-11"
      >
        {{ t('CATALOG.PANEL.EMPTY') }}
      </p>
      <ul class="grid grid-cols-2 gap-3 !m-0 list-none">
        <li
          v-for="product in visibleProducts"
          :key="product.id"
          class="list-none"
        >
          <CatalogProductCard
            :product="product"
            @add="addVariant"
            @send="sendVariant"
            @view="productDetailsRef.open($event)"
          />
        </li>
      </ul>
      <IntersectionObserver
        v-if="hasMore && !isLoading"
        :options="LOAD_MORE_OBSERVER_OPTIONS"
        @observed="fetchProducts(page + 1)"
      />
      <Spinner v-if="isLoading" class="self-center" />
    </div>

    <footer class="flex flex-col gap-2 px-4 py-3 border-t border-n-weak">
      <p class="!m-0 text-center text-label-small text-n-slate-11">
        {{ t('CATALOG.PANEL.SUBTOTAL') }}
        <span class="text-n-slate-12">{{ formatPrice(cart?.total || 0) }}</span>
      </p>
      <Button
        :label="t('CATALOG.PANEL.SEND_CATALOG')"
        icon="i-lucide-send"
        size="sm"
        class="justify-center"
        :disabled="!visibleProducts.length"
        @click="sendCatalog"
      />
      <Button
        :label="t('CATALOG.PANEL.SEND_ORDER_SUMMARY')"
        icon="i-lucide-receipt-text"
        variant="outline"
        size="sm"
        class="justify-center"
        :disabled="!hasCartItems"
        @click="sendSummary"
      />
    </footer>
    <CatalogProductDetails
      ref="productDetailsRef"
      @add="addVariant"
      @send="sendVariant"
    />
  </div>
</template>
