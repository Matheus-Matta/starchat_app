<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { frontendURL } from 'dashboard/helper/URLHelper';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import CatalogCartsAPI from 'dashboard/api/catalog/carts';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import CatalogCartDelivery from './CatalogCartDelivery.vue';
import CatalogCartPayment from './CatalogCartPayment.vue';
import CatalogCartCoupon from './CatalogCartCoupon.vue';
import { SEARCH_DEBOUNCE_MS } from 'dashboard/routes/dashboard/catalog/constants';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  // The sales panel has its own product list, so it hides this quick search.
  searchable: { type: Boolean, default: true },
});

const { t } = useI18n();
const conversationId = computed(() => props.conversationId);
const {
  cart,
  fetchCart,
  addItem,
  updateItem,
  removeItem,
  sendSummary,
  closeCart,
  createOrder,
} = useCatalogCart(conversationId);
const { accountId } = useAccount();
const isCreatingOrder = ref(false);

const query = ref('');
const results = ref([]);

const items = computed(() => cart.value?.items || []);
const topLevelItems = computed(() =>
  items.value.filter(item => !item.parent_item_id)
);
const childrenOf = item =>
  items.value.filter(child => child.parent_item_id === item.id);
// The order is invoiced to the customer's CPF or CNPJ; without a freight it is picked up at the store.
// The first customer detail the account requires for an order that is still missing.
const MISSING_DETAIL_MESSAGES = {
  document: 'CATALOG.CART.MISSING_DOCUMENT',
  email: 'CATALOG.CART.MISSING_EMAIL',
};
const missingDetail = computed(() => cart.value?.missing_customer_detail);
const unitsCount = computed(() =>
  items.value.reduce((sum, item) => sum + Number(item.quantity), 0)
);

const searchVariants = useDebounceFn(async () => {
  if (!query.value) {
    results.value = [];
    return;
  }
  const { data } = await CatalogProductsAPI.get({
    q: query.value,
    active: true,
  });
  results.value = data.payload.flatMap(product =>
    product.variants
      .filter(variant => variant.active)
      .map(variant => ({ ...variant, productType: product.product_type }))
  );
}, SEARCH_DEBOUNCE_MS);

const addVariant = async variant => {
  await addItem({ variantId: variant.id });
  query.value = '';
  results.value = [];
};

const sendVariant = async variant => {
  try {
    await CatalogCartsAPI.sendProducts(props.conversationId, [variant.id]);
    useAlert(t('CATALOG.CART.PRODUCT_SENT'));
  } catch (error) {
    useAlert(parseAPIErrorResponse(error));
  }
};

// Zero removes the item; the server refuses quantities the product can't be sold in.
const changeQuantity = (item, quantity) => {
  if (Number(quantity) !== Number(item.quantity)) updateItem(item.id, quantity);
};

const placeOrder = async () => {
  isCreatingOrder.value = true;
  const order = await createOrder();
  isCreatingOrder.value = false;
  if (!order) return;

  useAlert(t('CATALOG.ORDERS.CREATED', { number: order.number }), {
    type: 'link',
    to: frontendURL(`accounts/${accountId.value}/catalog/orders/${order.id}`),
    message: t('CATALOG.ORDERS.VIEW'),
  });
};

watch(query, searchVariants);
watch(conversationId, fetchCart, { immediate: true });
</script>

<template>
  <div class="flex flex-col gap-4 px-4 pb-4">
    <div v-if="searchable" class="flex flex-col gap-2">
      <Input
        v-model="query"
        type="search"
        :placeholder="t('CATALOG.CART.SEARCH')"
      />
      <ul
        v-if="results.length"
        class="flex flex-col !m-0 list-none divide-y divide-n-weak"
      >
        <li
          v-for="variant in results"
          :key="variant.id"
          class="flex items-center justify-between gap-2 py-1.5"
        >
          <div class="flex flex-col min-w-0">
            <span class="truncate text-body-main text-n-slate-12">
              {{ variant.display_name }}
            </span>
            <span class="text-label-small text-n-slate-10">
              {{ formatPrice(variant.promotional_price || variant.price) }}
            </span>
          </div>
          <div class="flex shrink-0">
            <Button
              icon="i-lucide-send"
              variant="ghost"
              color="slate"
              size="xs"
              :aria-label="t('CATALOG.CART.SEND_PRODUCT')"
              @click="sendVariant(variant)"
            />
            <Button
              icon="i-lucide-plus"
              variant="ghost"
              size="xs"
              :aria-label="t('CATALOG.CART.ADD')"
              @click="addVariant(variant)"
            />
          </div>
        </li>
      </ul>
    </div>

    <div
      v-if="!items.length"
      class="flex flex-col items-center gap-2 px-4 py-8 text-center border border-dashed rounded-xl border-n-weak"
    >
      <span class="text-3xl i-lucide-shopping-cart text-n-slate-9" />
      <span class="text-body-main text-n-slate-12">
        {{ t('CATALOG.CART.EMPTY_TITLE') }}
      </span>
      <span class="text-label-small text-n-slate-10">
        {{ t('CATALOG.CART.EMPTY') }}
      </span>
    </div>
    <template v-else>
      <p
        v-if="cart.customer_ordered_at"
        class="flex items-center gap-1.5 px-2 py-1 !m-0 rounded-md text-label-small bg-n-teal-3 text-n-teal-11"
      >
        <span class="i-lucide-message-circle shrink-0" />
        {{ t('CATALOG.CART.FROM_WHATSAPP') }}
      </p>

      <ul class="flex flex-col !m-0 list-none divide-y divide-n-weak">
        <li
          v-for="item in topLevelItems"
          :key="item.id"
          class="flex flex-col gap-3 py-3 list-none"
        >
          <div
            v-for="line in [item, ...childrenOf(item)]"
            :key="line.id"
            class="flex gap-3"
            :class="{ 'ps-6': line.parent_item_id }"
          >
            <img
              v-if="line.image_url"
              :src="line.image_url"
              :alt="line.name"
              class="object-cover rounded-lg shrink-0"
              :class="line.parent_item_id ? 'size-10' : 'size-14'"
            />
            <span
              v-else
              class="flex items-center justify-center rounded-lg shrink-0 bg-n-alpha-2"
              :class="line.parent_item_id ? 'size-10' : 'size-14'"
            >
              <span
                class="text-n-slate-9"
                :class="
                  line.kind === 'service'
                    ? 'i-lucide-wrench'
                    : 'i-lucide-package'
                "
              />
            </span>

            <div class="flex flex-col flex-1 min-w-0 gap-1.5">
              <div class="flex items-start gap-1">
                <span
                  class="flex-1 text-body-main text-n-slate-12 line-clamp-2"
                >
                  {{ line.name }}
                </span>
                <Button
                  v-tooltip.top="t('CATALOG.CART.REMOVE')"
                  icon="i-lucide-trash-2"
                  variant="ghost"
                  color="ruby"
                  size="xs"
                  :aria-label="t('CATALOG.CART.REMOVE')"
                  @click="removeItem(line.id)"
                />
              </div>
              <span
                v-if="line.kind !== 'product'"
                class="self-start px-1.5 rounded-md text-label-small bg-n-alpha-2 text-n-slate-11"
              >
                {{ t(`CATALOG.RULE_KINDS.${line.kind}`) }}
                <template v-if="line.automatic">
                  · {{ t('CATALOG.RULES.AUTOMATIC') }}
                </template>
              </span>
              <div class="flex items-center justify-between gap-2">
                <div
                  class="inline-flex items-center border rounded-lg border-n-weak"
                >
                  <button
                    type="button"
                    class="flex items-center justify-center rounded-s-lg size-7 text-n-slate-11 hover:bg-n-alpha-2"
                    :aria-label="t('CATALOG.CART.DECREASE')"
                    @click="changeQuantity(line, Number(line.quantity) - 1)"
                  >
                    <span class="i-lucide-minus" />
                  </button>
                  <input
                    type="number"
                    min="0"
                    :value="Number(line.quantity)"
                    class="!w-10 !h-7 !m-0 !p-0 !border-0 !rounded-none !bg-transparent text-center text-body-main"
                    :aria-label="t('CATALOG.CART.QUANTITY')"
                    @change="changeQuantity(line, $event.target.value)"
                  />
                  <button
                    type="button"
                    class="flex items-center justify-center rounded-e-lg size-7 text-n-slate-11 hover:bg-n-alpha-2"
                    :aria-label="t('CATALOG.CART.INCREASE')"
                    @click="changeQuantity(line, Number(line.quantity) + 1)"
                  >
                    <span class="i-lucide-plus" />
                  </button>
                </div>
                <div class="flex flex-col items-end">
                  <span class="text-body-main text-n-slate-12">
                    {{ formatPrice(line.total) }}
                  </span>
                  <span
                    v-if="Number(line.quantity) !== 1"
                    class="text-label-small text-n-slate-10"
                  >
                    {{
                      t('CATALOG.CART.EACH', {
                        price: formatPrice(line.unit_price),
                      })
                    }}
                  </span>
                </div>
              </div>
            </div>
          </div>
        </li>
      </ul>

      <div v-if="cart.suggestions.length" class="flex flex-col gap-2">
        <span class="text-label-small text-n-slate-11">
          {{ t('CATALOG.CART.OFFER_TOO') }}
        </span>
        <ul class="flex gap-2 pb-1 !m-0 overflow-x-auto list-none">
          <li
            v-for="suggestion in cart.suggestions"
            :key="`${suggestion.parent_item_id}-${suggestion.variant_id}`"
            class="flex flex-col w-32 overflow-hidden list-none border shrink-0 rounded-xl border-n-weak bg-n-solid-1"
          >
            <img
              v-if="suggestion.image_url"
              :src="suggestion.image_url"
              :alt="suggestion.name"
              class="object-cover w-full aspect-[4/3]"
            />
            <span
              v-else
              class="flex items-center justify-center w-full aspect-[4/3] bg-n-alpha-2"
            >
              <span
                class="text-xl text-n-slate-9"
                :class="
                  suggestion.kind === 'service'
                    ? 'i-lucide-wrench'
                    : 'i-lucide-package'
                "
              />
            </span>
            <div class="flex flex-col flex-1 gap-1 p-2">
              <span class="text-label-small text-n-slate-10">
                {{ t(`CATALOG.RULE_KINDS.${suggestion.kind}`) }}
              </span>
              <span class="text-label-small text-n-slate-12 line-clamp-2">
                {{ suggestion.name }}
              </span>
              <span class="mt-auto text-body-main text-n-slate-12">
                {{ formatPrice(suggestion.price) }}
              </span>
              <Button
                :label="t('CATALOG.PANEL.ADD')"
                icon="i-lucide-plus"
                size="xs"
                class="justify-center"
                @click="
                  addItem({
                    variantId: suggestion.variant_id,
                    parentItemId: suggestion.parent_item_id,
                  })
                "
              />
            </div>
          </li>
        </ul>
      </div>

      <CatalogCartDelivery :conversation-id="conversationId" />
      <CatalogCartPayment :conversation-id="conversationId" />
      <CatalogCartCoupon :conversation-id="conversationId" />

      <div class="flex flex-col gap-2 p-3 rounded-xl bg-n-alpha-1">
        <div class="flex items-center justify-between text-n-slate-11">
          <span class="text-label-small">
            {{ t('CATALOG.CART.UNITS', { count: unitsCount }, unitsCount) }}
          </span>
          <span class="text-label-small">
            {{ formatPrice(cart.items_total) }}
          </span>
        </div>
        <div
          v-if="cart.freight"
          class="flex items-center justify-between text-n-slate-11"
        >
          <span class="text-label-small">
            {{ t('CATALOG.DELIVERY.FREIGHT', { name: cart.freight.name }) }}
          </span>
          <span class="text-label-small">
            {{ formatPrice(cart.freight.value) }}
          </span>
        </div>
        <div
          v-if="Number(cart.coupon_discount)"
          class="flex items-center justify-between text-n-teal-11"
        >
          <span class="text-label-small">
            {{ t('CATALOG.CART.COUPON', { code: cart.coupon_code }) }}
          </span>
          <span class="text-label-small">
            -{{ formatPrice(cart.coupon_discount) }}
          </span>
        </div>
        <div
          v-if="Number(cart.payment_discount)"
          class="flex items-center justify-between text-n-teal-11"
        >
          <span class="text-label-small">
            {{ t('CATALOG.CART.PAYMENT_DISCOUNT') }}
          </span>
          <span class="text-label-small">
            -{{ formatPrice(cart.payment_discount) }}
          </span>
        </div>
        <div class="flex items-baseline justify-between text-n-slate-12">
          <span class="text-body-main">{{ t('CATALOG.CART.TOTAL') }}</span>
          <span class="text-heading-2">{{ formatPrice(cart.total) }}</span>
        </div>
        <p v-if="missingDetail" class="!m-0 text-label-small text-n-amber-11">
          {{ t(MISSING_DETAIL_MESSAGES[missingDetail]) }}
        </p>
        <p
          v-else-if="!cart.freight"
          class="!m-0 text-label-small text-n-slate-11"
        >
          {{ t('CATALOG.CART.PICKUP_HINT') }}
        </p>
        <Button
          :label="t('CATALOG.CART.CREATE_ORDER')"
          icon="i-lucide-receipt"
          size="sm"
          class="justify-center"
          :disabled="!!missingDetail"
          :is-loading="isCreatingOrder"
          @click="placeOrder"
        />
        <Button
          :label="t('CATALOG.CART.SEND_SUMMARY')"
          icon="i-lucide-send"
          variant="faded"
          size="sm"
          class="justify-center"
          @click="sendSummary"
        />
        <Button
          :label="t('CATALOG.CART.CLOSE')"
          variant="ghost"
          color="slate"
          size="sm"
          class="justify-center"
          @click="closeCart"
        />
      </div>
    </template>
  </div>
</template>
