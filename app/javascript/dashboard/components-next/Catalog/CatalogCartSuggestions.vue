<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { LocalStorage } from 'shared/helpers/localStorage';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { useAccount } from 'dashboard/composables/useAccount';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import Button from 'dashboard/components-next/button/Button.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import { formatCurrency } from 'dashboard/routes/dashboard/catalog/helpers';

// What the rules offer with the products in the cart, as replies the agent can send, so
// an essential item or service isn't forgotten.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  inboxType: { type: String, default: '' },
  messageCount: { type: Number, default: 0 },
});

const { t, locale } = useI18n();
const { accountId } = useAccount();
const conversationId = computed(() => props.conversationId);
const { cart, isCatalogEnabled, fetchCart } = useCatalogCart(conversationId);

const dismissedKey = ref(null);

const suggestions = computed(() =>
  cart.value?.items.length ? cart.value.suggestions : []
);
// Hiding holds until the offer changes, so a new product in the cart brings its suggestions back.
const suggestionsKey = computed(
  () =>
    `${props.conversationId}:${suggestions.value.map(suggestion => suggestion.variant_id).join(',')}`
);
const isDismissed = computed(
  () =>
    dismissedKey.value === suggestionsKey.value ||
    LocalStorage.getFlag(
      LOCAL_STORAGE_KEYS.DISMISSED_CATALOG_CART_SUGGESTIONS,
      accountId.value,
      suggestionsKey.value
    )
);

const suggestionText = suggestion =>
  t('CATALOG.CART.SUGGESTION_TEXT', {
    parent: suggestion.parent_name,
    name: suggestion.name,
    price: formatCurrency(suggestion.price, locale.value),
  });

const dismiss = () => {
  LocalStorage.setFlag(
    LOCAL_STORAGE_KEYS.DISMISSED_CATALOG_CART_SUGGESTIONS,
    accountId.value,
    suggestionsKey.value
  );
  dismissedKey.value = suggestionsKey.value;
};

// The offer goes into the reply, so the suggestions have done their job.
const insertIntoReply = suggestion => {
  const event = [INBOX_TYPES.WEB, INBOX_TYPES.EMAIL].includes(props.inboxType)
    ? BUS_EVENTS.INSERT_INTO_RICH_EDITOR
    : BUS_EVENTS.INSERT_INTO_NORMAL_EDITOR;
  emitter.emit(event, suggestionText(suggestion));
  dismiss();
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
  <li
    v-if="suggestions.length && !isDismissed"
    class="flex justify-end gap-1 px-4 mt-4 list-none group"
  >
    <div class="flex flex-col items-end gap-1 max-w-[320px]">
      <div class="flex items-center gap-1">
        <span class="text-label-small text-n-slate-11">
          {{ t('CATALOG.CART.SUGGESTIONS_TITLE') }}
        </span>
        <Button
          v-tooltip.top="t('CATALOG.CART.SUGGESTIONS_DISMISS')"
          icon="i-lucide-x"
          variant="faded"
          color="slate"
          size="xs"
          class="group-hover:!text-n-ruby-11"
          :aria-label="t('CATALOG.CART.SUGGESTIONS_DISMISS')"
          @click="dismiss"
        />
      </div>
      <button
        v-for="suggestion in suggestions"
        :key="suggestion.variant_id"
        v-tooltip.top="{
          content: suggestionText(suggestion),
          delay: { show: 600, hide: 0 },
        }"
        type="button"
        class="flex items-center min-w-0 gap-1.5 px-2.5 py-1 border rounded-lg shadow-sm text-start text-label-small bg-n-slate-3 border-n-slate-6 text-n-slate-12 hover:bg-n-slate-5"
        @click="insertIntoReply(suggestion)"
      >
        <span class="truncate">{{ suggestion.name }}</span>
        <span class="shrink-0">
          {{ formatCurrency(suggestion.price, locale) }}
        </span>
      </button>
    </div>
    <Avatar
      v-tooltip.top="t('CATALOG.CART.SUGGESTIONS_POWERED_BY')"
      :size="16"
      name="starchats-ai"
      icon-name="i-lucide-sparkles"
      class="mt-0.5"
    />
  </li>
</template>
