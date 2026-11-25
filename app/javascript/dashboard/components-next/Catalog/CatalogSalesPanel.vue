<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import Button from 'dashboard/components-next/button/Button.vue';
import CatalogProductBrowser from './CatalogProductBrowser.vue';
import CatalogCartPanel from './CatalogCartPanel.vue';
import CatalogContactCarts from './CatalogContactCarts.vue';
import CatalogContactOrders from './CatalogContactOrders.vue';

const props = defineProps({
  currentChat: { type: Object, required: true },
});

const VIEWS = { PRODUCTS: 'products', CART: 'cart', HISTORY: 'history' };

const VIEW_TITLES = {
  [VIEWS.PRODUCTS]: 'CATALOG.PANEL.TITLE',
  [VIEWS.CART]: 'CATALOG.PANEL.CART_TITLE',
  [VIEWS.HISTORY]: 'CATALOG.PANEL.HISTORY_TITLE',
};

const { t } = useI18n();
const { uiSettings, updateUISettings } = useUISettings();
const conversationId = computed(() => props.currentChat.id);
const { cart, fetchCart, isCatalogEnabled } = useCatalogCart(conversationId);

const view = ref(VIEWS.PRODUCTS);

const isOpen = computed(
  () => isCatalogEnabled.value && uiSettings.value.is_catalog_panel_open
);
const itemsCount = computed(() => cart.value?.items.length || 0);

const closePanel = () => updateUISettings({ is_catalog_panel_open: false });

// The header shows the cart count, so the cart loads with the panel and follows the conversation.
watch(
  [conversationId, isOpen],
  () => {
    if (isOpen.value) fetchCart();
  },
  { immediate: true }
);
</script>

<template>
  <aside
    v-if="isOpen"
    class="fixed top-0 z-40 flex flex-col w-full h-full max-w-md overflow-hidden shadow-lg bg-n-surface-2 ltr:right-0 rtl:left-0 md:static md:w-[400px] md:min-w-[400px] 2xl:w-[440px] 2xl:min-w-[440px] ltr:border-l rtl:border-r border-n-weak md:shadow-none"
  >
    <header
      class="flex items-center justify-between h-12 gap-2 px-4 border-b shrink-0 border-n-weak"
    >
      <div class="flex items-center min-w-0 gap-1">
        <Button
          v-if="view !== VIEWS.PRODUCTS"
          icon="i-lucide-arrow-left"
          variant="ghost"
          color="slate"
          size="sm"
          :aria-label="t('CATALOG.PANEL.BACK_TO_PRODUCTS')"
          @click="view = VIEWS.PRODUCTS"
        />
        <span class="text-sm font-medium truncate text-n-slate-12">
          {{ t(VIEW_TITLES[view]) }}
        </span>
      </div>
      <div class="flex items-center">
        <Button
          v-tooltip.bottom="t('CATALOG.PANEL.HISTORY_TITLE')"
          icon="i-lucide-history"
          variant="ghost"
          :color="view === VIEWS.HISTORY ? 'blue' : 'slate'"
          size="sm"
          :aria-label="t('CATALOG.PANEL.HISTORY_TITLE')"
          @click="view = VIEWS.HISTORY"
        />
        <div class="relative">
          <Button
            v-tooltip.bottom="t('CATALOG.PANEL.CART_TITLE')"
            icon="i-lucide-shopping-cart"
            variant="ghost"
            :color="view === VIEWS.CART ? 'blue' : 'slate'"
            size="sm"
            :aria-label="t('CATALOG.PANEL.CART_TITLE')"
            @click="view = VIEWS.CART"
          />
          <span
            v-if="itemsCount"
            class="absolute top-0 grid h-4 px-1 font-medium leading-3 text-white rounded-full pointer-events-none end-0 min-w-4 place-items-center text-xxs bg-n-ruby-9"
          >
            {{ itemsCount }}
          </span>
        </div>
        <Button
          v-tooltip.bottom="$t('GENERAL.CLOSE')"
          icon="i-lucide-x"
          variant="ghost"
          color="slate"
          size="sm"
          :aria-label="$t('GENERAL.CLOSE')"
          @click="closePanel"
        />
      </div>
    </header>

    <CatalogProductBrowser
      v-if="view === VIEWS.PRODUCTS"
      class="flex-1"
      :conversation-id="conversationId"
    />
    <div v-else-if="view === VIEWS.CART" class="flex-1 pt-3 overflow-y-auto">
      <CatalogCartPanel :conversation-id="conversationId" :searchable="false" />
    </div>
    <div v-else class="flex-1 pt-3 overflow-y-auto">
      <CatalogContactOrders
        :contact-id="currentChat.meta.sender.id"
        :refresh-key="cart?.id ?? 'none'"
      />
      <CatalogContactCarts
        :contact-id="currentChat.meta.sender.id"
        :conversation-id="conversationId"
      />
    </div>
  </aside>
  <template v-else />
</template>
