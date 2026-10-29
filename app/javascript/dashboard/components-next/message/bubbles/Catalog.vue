<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import BaseBubble from './Base.vue';
import { useMessageContext } from '../provider.js';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

// Products sent from the catalog, or the WhatsApp cart a customer sent as an order.
const { content, contentAttributes } = useMessageContext();
const { t } = useI18n();

const order = computed(() => contentAttributes.value?.catalogOrder);
const items = computed(
  () => order.value?.items || contentAttributes.value?.catalogItems || []
);
const orderTotal = computed(() =>
  items.value.reduce(
    (total, item) => total + Number(item.price) * Number(item.quantity),
    0
  )
);
</script>

<template>
  <BaseBubble class="px-4 py-3 min-w-64 max-w-lg" data-bubble-name="catalog">
    <div class="flex items-center gap-2 font-medium">
      <span
        class="size-4"
        :class="order ? 'i-lucide-shopping-cart' : 'i-lucide-package'"
      />
      {{ order ? t('CATALOG.BUBBLE.ORDER') : t('CATALOG.BUBBLE.PRODUCTS') }}
    </div>
    <p v-if="content" class="mt-2 whitespace-pre-wrap break-words">
      {{ content }}
    </p>
    <ul class="mt-3 space-y-1.5">
      <li
        v-for="item in items"
        :key="item.sku"
        class="flex justify-between gap-4"
      >
        <span class="break-words">
          <template v-if="order">{{ Number(item.quantity) }}x </template>
          {{ item.name }}
        </span>
        <span class="shrink-0">{{ formatPrice(item.price) }}</span>
      </li>
    </ul>
    <div
      v-if="order"
      class="flex justify-between pt-2 mt-2 font-medium border-t border-n-weak"
    >
      <span>{{ t('CATALOG.BUBBLE.TOTAL') }}</span>
      <span>{{ formatPrice(orderTotal) }}</span>
    </div>
  </BaseBubble>
</template>
