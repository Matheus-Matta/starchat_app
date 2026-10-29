<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import CatalogCartsAPI from 'dashboard/api/catalog/carts';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { SEARCH_DEBOUNCE_MS } from 'dashboard/routes/dashboard/catalog/constants';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

const props = defineProps({
  conversationId: { type: [Number, String], required: true },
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
} = useCatalogCart(conversationId);

const query = ref('');
const results = ref([]);

const items = computed(() => cart.value?.items || []);
const topLevelItems = computed(() =>
  items.value.filter(item => !item.parent_item_id)
);
const childrenOf = item =>
  items.value.filter(child => child.parent_item_id === item.id);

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

const changeQuantity = (item, quantity) => {
  if (Number(quantity) !== Number(item.quantity)) updateItem(item.id, quantity);
};

watch(query, searchVariants);
watch(conversationId, fetchCart, { immediate: true });
</script>

<template>
  <div class="flex flex-col gap-4 px-4 pb-4">
    <div class="flex flex-col gap-2">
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

    <p v-if="!items.length" class="text-body-main text-n-slate-11">
      {{ t('CATALOG.CART.EMPTY') }}
    </p>
    <template v-else>
      <p
        v-if="cart.customer_ordered_at"
        class="px-2 py-1 rounded-md text-label-small bg-n-teal-3 text-n-teal-11"
      >
        {{ t('CATALOG.CART.FROM_WHATSAPP') }}
      </p>
      <ul class="flex flex-col gap-2 !m-0 list-none">
        <li v-for="item in topLevelItems" :key="item.id" class="list-none">
          <div
            v-for="line in [item, ...childrenOf(item)]"
            :key="line.id"
            class="flex items-center gap-2 py-1"
            :class="{ 'ps-4': line.parent_item_id }"
          >
            <div class="flex flex-col flex-1 min-w-0">
              <span class="truncate text-body-main text-n-slate-12">
                {{ line.name }}
              </span>
              <span class="text-label-small text-n-slate-10">
                <template v-if="line.kind !== 'product'">
                  {{ t(`CATALOG.RULE_KINDS.${line.kind}`) }} ·
                </template>
                {{ formatPrice(line.unit_price) }}
              </span>
            </div>
            <input
              type="number"
              min="0"
              :value="Number(line.quantity)"
              class="!w-16 shrink-0 !mb-0 !py-1 !px-2 text-body-main"
              :aria-label="t('CATALOG.CART.QUANTITY')"
              @change="changeQuantity(line, $event.target.value)"
            />
            <Button
              icon="i-lucide-trash-2"
              variant="ghost"
              color="ruby"
              size="xs"
              :aria-label="t('CATALOG.CART.REMOVE')"
              @click="removeItem(line.id)"
            />
          </div>
        </li>
      </ul>
      <div class="flex items-center justify-between text-n-slate-12">
        <span class="text-body-main">{{ t('CATALOG.CART.TOTAL') }}</span>
        <span class="text-heading-3">{{ formatPrice(cart.total) }}</span>
      </div>

      <div v-if="cart.suggestions.length" class="flex flex-col gap-1">
        <span class="text-label-small text-n-slate-11">
          {{ t('CATALOG.CART.OFFER_TOO') }}
        </span>
        <div
          v-for="suggestion in cart.suggestions"
          :key="`${suggestion.parent_item_id}-${suggestion.variant_id}`"
          class="flex items-center justify-between gap-2"
        >
          <span class="truncate text-body-main text-n-slate-12">
            {{ suggestion.name }} · {{ formatPrice(suggestion.price) }}
          </span>
          <Button
            icon="i-lucide-plus"
            variant="ghost"
            size="xs"
            :aria-label="t('CATALOG.CART.ADD')"
            @click="
              addItem({
                variantId: suggestion.variant_id,
                parentItemId: suggestion.parent_item_id,
              })
            "
          />
        </div>
      </div>

      <div class="flex gap-2">
        <Button
          :label="t('CATALOG.CART.SEND_SUMMARY')"
          size="sm"
          class="flex-1"
          @click="sendSummary"
        />
        <Button
          :label="t('CATALOG.CART.CLOSE')"
          variant="faded"
          color="slate"
          size="sm"
          @click="closeCart"
        />
      </div>
    </template>
  </div>
</template>
