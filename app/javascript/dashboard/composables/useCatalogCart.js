import { reactive, computed, toValue } from 'vue';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import CatalogCartsAPI from 'dashboard/api/catalog/carts';

// One cart per conversation, shared by the side panel and the reply suggestions.
const carts = reactive({});

export function useCatalogCart(conversationId) {
  const { isCloudFeatureEnabled } = useAccount();

  const isCatalogEnabled = computed(() =>
    isCloudFeatureEnabled(FEATURE_FLAGS.CATALOG)
  );
  const cart = computed(() => carts[toValue(conversationId)] ?? null);

  const run = async request => {
    const id = toValue(conversationId);
    try {
      const { data } = await request(id);
      carts[id] = data;
    } catch (error) {
      useAlert(parseAPIErrorResponse(error));
    }
  };

  return {
    cart,
    isCatalogEnabled,
    fetchCart: () => run(id => CatalogCartsAPI.get(id)),
    addItem: item => run(id => CatalogCartsAPI.addItem(id, item)),
    updateItem: (itemId, quantity) =>
      run(id => CatalogCartsAPI.updateItem(id, itemId, quantity)),
    removeItem: itemId => run(id => CatalogCartsAPI.removeItem(id, itemId)),
    sendSummary: () => run(id => CatalogCartsAPI.sendSummary(id)),
    closeCart: () => run(id => CatalogCartsAPI.close(id)),
  };
}
