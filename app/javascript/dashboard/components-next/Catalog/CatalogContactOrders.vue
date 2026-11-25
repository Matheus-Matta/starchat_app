<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { frontendURL } from 'dashboard/helper/URLHelper';
import CatalogOrdersAPI from 'dashboard/api/catalog/orders';
import CatalogOrderStatusBadge from './CatalogOrderStatusBadge.vue';
import {
  formatCurrency,
  formatDateTime,
} from 'dashboard/routes/dashboard/catalog/helpers';

// The latest orders of the contact, from any conversation the agent can open.
const props = defineProps({
  contactId: { type: Number, required: true },
  // A new order from this panel's cart shows up as soon as it is created.
  refreshKey: { type: [Number, String], default: 0 },
});

const LISTED_ITEMS = 3;

const { t, locale } = useI18n();
const { accountId } = useAccount();
const orders = ref([]);
const isLoaded = ref(false);

const fetchOrders = async () => {
  const { data } = await CatalogOrdersAPI.get({ contactId: props.contactId });
  orders.value = data.payload;
  isLoaded.value = true;
};

const orderLink = order =>
  frontendURL(`accounts/${accountId.value}/catalog/orders/${order.id}`);

watch(() => [props.contactId, props.refreshKey], fetchOrders, {
  immediate: true,
});
</script>

<template>
  <div class="flex flex-col gap-2 px-4 pb-4">
    <span class="text-label-small text-n-slate-11">
      {{ t('CATALOG.ORDERS.CONTACT_ORDERS') }}
    </span>
    <p
      v-if="isLoaded && !orders.length"
      class="!m-0 text-body-main text-n-slate-11"
    >
      {{ t('CATALOG.ORDERS.NO_CONTACT_ORDERS') }}
    </p>
    <ul class="flex flex-col gap-2 !m-0 list-none">
      <li v-for="order in orders" :key="order.id" class="list-none">
        <router-link
          :to="orderLink(order)"
          class="flex flex-col gap-1 p-3 border rounded-lg border-n-weak hover:bg-n-alpha-1"
        >
          <div class="flex items-center justify-between gap-2">
            <span class="text-body-main text-n-slate-12">
              {{ t('CATALOG.ORDERS.NUMBER', { number: order.number }) }}
            </span>
            <CatalogOrderStatusBadge :status="order.overall_status" />
          </div>
          <span class="text-label-small text-n-slate-10">
            {{ formatDateTime(order.created_at, locale) }}
            · {{ t(`CATALOG.ORDERS.PAYMENT_STATUSES.${order.payment_status}`) }}
          </span>
          <span
            v-for="item in order.items.slice(0, LISTED_ITEMS)"
            :key="item.id"
            class="truncate text-label-small text-n-slate-12"
            :class="{ 'ps-3': item.parent_item_id }"
          >
            {{ Number(item.quantity) }}x {{ item.name }}
          </span>
          <span
            v-if="order.items.length > LISTED_ITEMS"
            class="text-label-small text-n-slate-10"
          >
            {{
              t(
                'CATALOG.ORDERS.MORE',
                { count: order.items.length - LISTED_ITEMS },
                order.items.length - LISTED_ITEMS
              )
            }}
          </span>
          <div class="flex items-center justify-between text-n-slate-12">
            <span class="text-label-small">{{ t('CATALOG.CART.TOTAL') }}</span>
            <span class="text-body-main">
              {{ formatCurrency(order.total, locale) }}
            </span>
          </div>
        </router-link>
      </li>
    </ul>
  </div>
</template>
