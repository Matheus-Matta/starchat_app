<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import Button from 'dashboard/components-next/button/Button.vue';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

// What the rules offer with the products in the cart, ready to send, so the agent never
// forgets an essential item or service.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  inboxType: { type: String, default: '' },
  messageCount: { type: Number, default: 0 },
});

const { t } = useI18n();
const conversationId = computed(() => props.conversationId);
const { cart, isCatalogEnabled, fetchCart, addItem } =
  useCatalogCart(conversationId);

const suggestions = computed(() => cart.value?.suggestions || []);

const suggestionText = suggestion =>
  t('CATALOG.CART.SUGGESTION_TEXT', {
    parent: suggestion.parent_name,
    name: suggestion.name,
    price: formatPrice(suggestion.price),
  });

const insertIntoReply = suggestion => {
  const event = [INBOX_TYPES.WEB, INBOX_TYPES.EMAIL].includes(props.inboxType)
    ? BUS_EVENTS.INSERT_INTO_RICH_EDITOR
    : BUS_EVENTS.INSERT_INTO_NORMAL_EDITOR;
  emitter.emit(event, suggestionText(suggestion));
};

// New messages can change the cart: a WhatsApp order, or Cosmos adding items.
watch(
  () => [props.conversationId, props.messageCount],
  () => {
    if (isCatalogEnabled.value) fetchCart();
  },
  { immediate: true }
);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <li v-if="suggestions.length" class="list-none px-4 py-2">
    <div class="flex flex-col gap-2 p-3 border rounded-lg border-n-weak">
      <span class="text-label-small text-n-slate-11">
        {{ t('CATALOG.CART.SUGGESTIONS_TITLE') }}
      </span>
      <div
        v-for="suggestion in suggestions"
        :key="`${suggestion.parent_item_id}-${suggestion.variant_id}`"
        class="flex items-center gap-2"
      >
        <button
          type="button"
          class="flex-1 px-3 py-1.5 text-start rounded-md text-body-main text-n-slate-12 bg-n-alpha-2 hover:bg-n-alpha-3"
          @click="insertIntoReply(suggestion)"
        >
          {{ suggestionText(suggestion) }}
        </button>
        <Button
          icon="i-lucide-shopping-cart"
          variant="faded"
          size="sm"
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
  </li>
</template>
