<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  formatAddress,
  formatPrice,
} from 'dashboard/routes/dashboard/catalog/helpers';

// Where the cart goes and the freight options quoted for the contact's address; the
// agent picks one and it joins the total.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const conversationId = computed(() => props.conversationId);
const { cart, chooseFreight, refreshFreight } = useCatalogCart(conversationId);

const isRefreshing = ref(false);
// The option being saved shows as chosen at once; the others wait for it.
const pendingId = ref(null);

const address = computed(() => cart.value?.delivery_address);
const billing = computed(() => cart.value?.billing_address);
const options = computed(() => cart.value?.freight_options || []);
const chosenId = computed(
  () => pendingId.value ?? cart.value?.freight?.table_id
);

const choose = async tableId => {
  if (pendingId.value || tableId === chosenId.value) return;
  pendingId.value = tableId;
  await chooseFreight(tableId);
  pendingId.value = null;
};

const refresh = async () => {
  isRefreshing.value = true;
  await refreshFreight();
  isRefreshing.value = false;
};
</script>

<template>
  <section class="flex flex-col gap-2 p-3 border rounded-xl border-n-weak">
    <div class="flex items-center justify-between">
      <span class="text-label-small text-n-slate-11">
        {{ t('CATALOG.DELIVERY.TITLE') }}
      </span>
      <Button
        v-if="address"
        v-tooltip.top="t('CATALOG.DELIVERY.REFRESH')"
        icon="i-lucide-refresh-cw"
        variant="ghost"
        color="slate"
        size="xs"
        :is-loading="isRefreshing"
        :aria-label="t('CATALOG.DELIVERY.REFRESH')"
        @click="refresh"
      />
    </div>
    <p v-if="!address" class="!m-0 text-body-main text-n-slate-11">
      {{ t('CATALOG.DELIVERY.NO_ADDRESS') }}
    </p>
    <template v-else>
      <div class="flex flex-col">
        <span class="text-body-main text-n-slate-12">
          {{ formatAddress(address) }}
        </span>
        <span v-if="billing" class="text-label-small text-n-slate-11">
          {{
            t('CATALOG.DELIVERY.BILLING_TO', {
              address: formatAddress(billing),
            })
          }}
        </span>
        <span
          v-if="cart.customer_document"
          class="text-label-small text-n-slate-11"
        >
          {{
            t('CATALOG.DELIVERY.DOCUMENT', { document: cart.customer_document })
          }}
        </span>
      </div>
      <p v-if="!options.length" class="!m-0 text-label-small text-n-slate-11">
        {{
          cart.freight_quoted_at
            ? t('CATALOG.DELIVERY.NO_TABLES')
            : t('CATALOG.DELIVERY.QUOTING')
        }}
      </p>
      <ul class="flex flex-col gap-1.5 !m-0 list-none">
        <li v-for="(option, index) in options" :key="option.table_id || index">
          <button
            type="button"
            class="flex items-center w-full gap-2 px-2.5 py-2 text-start rounded-lg outline outline-1 -outline-offset-1 disabled:cursor-default"
            :class="
              chosenId === option.table_id
                ? 'outline-n-brand bg-n-brand/5'
                : 'outline-n-weak hover:bg-n-alpha-1'
            "
            :disabled="!option.value || Boolean(pendingId)"
            @click="choose(option.table_id)"
          >
            <span
              class="grid rounded-full size-4 shrink-0 place-items-center outline outline-1"
              :class="
                chosenId === option.table_id
                  ? 'outline-n-brand'
                  : 'outline-n-slate-8'
              "
            >
              <span
                v-if="pendingId === option.table_id"
                class="size-3 i-lucide-loader-circle animate-spin text-n-brand"
              />
              <span
                v-else-if="chosenId === option.table_id"
                class="rounded-full size-2 bg-n-brand"
              />
            </span>
            <span class="flex flex-col flex-1 min-w-0">
              <span class="text-body-main text-n-slate-12">
                {{ option.name || t('CATALOG.DELIVERY.UNAVAILABLE') }}
              </span>
              <span
                class="text-label-small"
                :class="option.error ? 'text-n-ruby-11' : 'text-n-slate-11'"
              >
                {{
                  option.error ||
                  [
                    option.detail,
                    t('CATALOG.FREIGHT.QUOTE.LEAD_DAYS', {
                      count: option.lead_days,
                    }),
                  ].join(' · ')
                }}
              </span>
            </span>
            <span v-if="option.value" class="text-body-main text-n-slate-12">
              {{ formatPrice(option.value) }}
            </span>
          </button>
        </li>
      </ul>
    </template>
  </section>
</template>
