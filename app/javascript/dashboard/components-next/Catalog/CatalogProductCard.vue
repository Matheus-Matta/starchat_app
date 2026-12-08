<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

const props = defineProps({
  // A product with at least one active variant.
  product: { type: Object, required: true },
});

const emit = defineEmits(['add', 'send', 'view']);

const { t } = useI18n();

const variants = computed(() =>
  props.product.variants.filter(variant => variant.active)
);
const priceOf = variant => Number(variant.promotional_price || variant.price);
// null means the stock isn't limited, as for services.
const isOutOfStock = variant =>
  variant.available_quantity !== null &&
  Number(variant.available_quantity) <= 0;

const cheapest = computed(() =>
  variants.value.reduce((best, variant) =>
    priceOf(variant) < priceOf(best) ? variant : best
  )
);
const hasPriceRange = computed(() =>
  variants.value.some(variant => priceOf(variant) !== priceOf(cheapest.value))
);
const imageUrl = computed(
  () => props.product.images[0]?.thumb_url || cheapest.value.image_url
);
const discount = computed(() => {
  const { price, promotional_price: promotionalPrice } = cheapest.value;
  if (!promotionalPrice) return 0;
  return Math.round((1 - Number(promotionalPrice) / Number(price)) * 100);
});
const isSoldOut = computed(() => variants.value.every(isOutOfStock));

// Products with several variants ask which one before adding or sending.
const pendingAction = ref(null);
const variantMenuItems = computed(() =>
  variants.value.map(variant => ({
    label: [
      variant.name,
      formatPrice(priceOf(variant)),
      isOutOfStock(variant) ? t('CATALOG.PANEL.OUT_OF_STOCK') : null,
      variant.sku,
    ]
      .filter(Boolean)
      .join(' · '),
    value: variant.id,
    action: pendingAction.value,
  }))
);

const emitAction = (action, variant) =>
  action === 'add' ? emit('add', variant) : emit('send', variant);

const act = action => {
  if (variants.value.length === 1) {
    emitAction(action, variants.value[0]);
    return;
  }
  pendingAction.value = pendingAction.value === action ? null : action;
};

const chooseVariant = ({ action, value }) => {
  pendingAction.value = null;
  emitAction(
    action,
    variants.value.find(variant => variant.id === value)
  );
};
</script>

<template>
  <article
    class="flex flex-col h-full border rounded-xl border-n-weak bg-n-solid-1"
  >
    <button
      v-tooltip.top="t('CATALOG.PANEL.VIEW_PRODUCT')"
      type="button"
      class="relative flex items-center justify-center h-28 p-2 overflow-hidden rounded-t-xl hover:opacity-80"
      :aria-label="t('CATALOG.PANEL.VIEW_PRODUCT')"
      @click="emit('view', product)"
    >
      <img
        v-if="imageUrl"
        :src="imageUrl"
        :alt="product.name"
        class="object-contain size-full"
      />
      <span v-else class="text-3xl i-lucide-package text-n-slate-9" />
      <span
        v-if="discount"
        class="absolute px-1.5 rounded-md top-2 start-2 text-label-small bg-n-ruby-3 text-n-ruby-11"
      >
        {{ t('CATALOG.PANEL.DISCOUNT', { percent: discount }) }}
      </span>
      <span
        v-if="isSoldOut"
        class="absolute inset-x-0 bottom-0 py-0.5 text-center text-label-small bg-n-solid-1/90 text-n-ruby-11"
      >
        {{ t('CATALOG.PANEL.OUT_OF_STOCK') }}
      </span>
    </button>

    <div class="flex flex-col flex-1 gap-2 px-3 pb-3">
      <h4
        class="!m-0 text-body-main text-n-slate-12 line-clamp-2 min-h-[2.5rem]"
      >
        {{ product.name }}
      </h4>
      <div class="flex flex-col">
        <span v-if="hasPriceRange" class="text-label-small text-n-brand">
          {{ t('CATALOG.PANEL.FROM_PRICE') }}
        </span>
        <s
          v-else-if="cheapest.promotional_price"
          class="text-label-small text-n-slate-10"
        >
          {{ formatPrice(cheapest.price) }}
        </s>
        <span class="text-heading-2 text-n-brand">
          {{ formatPrice(priceOf(cheapest)) }}
        </span>
      </div>
      <div
        v-on-clickaway="() => (pendingAction = null)"
        class="relative flex justify-end gap-1.5 mt-auto"
      >
        <Button
          v-tooltip.top="t('CATALOG.CART.SEND_PRODUCT')"
          icon="i-lucide-send"
          size="sm"
          :aria-label="t('CATALOG.CART.SEND_PRODUCT')"
          @click="act('send')"
        />
        <Button
          v-tooltip.top="t('CATALOG.CART.ADD')"
          icon="i-lucide-shopping-cart"
          size="sm"
          :aria-label="t('CATALOG.CART.ADD')"
          @click="act('add')"
        />
        <DropdownMenu
          v-if="pendingAction"
          :menu-items="variantMenuItems"
          class="z-50 mb-1 w-52 bottom-full ltr:right-0 rtl:left-0"
          @action="chooseVariant"
        />
      </div>
    </div>
  </article>
</template>
