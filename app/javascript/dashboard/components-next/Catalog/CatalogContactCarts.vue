<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import { dynamicTime } from 'shared/helpers/timeHelper';
import CatalogContactCartsAPI from 'dashboard/api/catalog/contactCarts';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

const props = defineProps({
  contactId: { type: Number, required: true },
  // The display id of the open conversation, whose cart the panel already shows.
  conversationId: { type: Number, required: true },
});

const { t } = useI18n();
const { accountId } = useAccount();
const carts = ref([]);
const isLoaded = ref(false);

const otherCarts = computed(() =>
  carts.value.filter(
    cart =>
      !(cart.conversation_id === props.conversationId && cart.status === 'open')
  )
);

const fetchCarts = async () => {
  try {
    const { data } = await CatalogContactCartsAPI.get(props.contactId);
    carts.value = data.payload;
    isLoaded.value = true;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error));
  }
};

const conversationLink = cart =>
  frontendURL(
    conversationUrl({ accountId: accountId.value, id: cart.conversation_id })
  );

const updatedAgo = cart =>
  dynamicTime(Math.floor(Date.parse(cart.updated_at) / 1000));

const quantityOf = item => Number(item.quantity);

watch(() => props.contactId, fetchCarts, { immediate: true });
</script>

<template>
  <div class="flex flex-col gap-2 px-4 pb-4">
    <span class="text-label-small text-n-slate-11">
      {{ t('CATALOG.PANEL.OTHER_CARTS') }}
    </span>
    <p
      v-if="isLoaded && !otherCarts.length"
      class="text-body-main text-n-slate-11"
    >
      {{ t('CATALOG.PANEL.NO_OTHER_CARTS') }}
    </p>
    <ul class="flex flex-col gap-2 !m-0 list-none">
      <li
        v-for="cart in otherCarts"
        :key="cart.id"
        class="flex flex-col gap-1 p-3 list-none border rounded-lg border-n-weak"
      >
        <div class="flex items-center justify-between gap-2">
          <router-link
            :to="conversationLink(cart)"
            class="text-body-main text-n-blue-11 hover:underline"
          >
            {{ t('CATALOG.PANEL.CONVERSATION', { id: cart.conversation_id }) }}
          </router-link>
          <span
            class="px-2 rounded-md text-label-small"
            :class="
              cart.status === 'open'
                ? 'bg-n-teal-3 text-n-teal-11'
                : 'bg-n-alpha-2 text-n-slate-11'
            "
          >
            {{ t(`CATALOG.PANEL.STATUSES.${cart.status}`) }}
          </span>
        </div>
        <span class="text-label-small text-n-slate-10">
          {{ updatedAgo(cart) }}
          <template v-if="cart.customer_ordered_at">
            · {{ t('CATALOG.BUBBLE.ORDER') }}
          </template>
        </span>
        <span
          v-for="item in cart.items"
          :key="item.id"
          class="truncate text-label-small text-n-slate-12"
          :class="{ 'ps-3': item.parent_item_id }"
        >
          {{ quantityOf(item) }}x {{ item.name }}
        </span>
        <div class="flex items-center justify-between text-n-slate-12">
          <span class="text-label-small">{{ t('CATALOG.CART.TOTAL') }}</span>
          <span class="text-body-main">{{ formatPrice(cart.total) }}</span>
        </div>
      </li>
    </ul>
  </div>
</template>
