import { reactive, computed, toValue } from 'vue';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import CatalogCartsAPI from 'dashboard/api/catalog/carts';

// One cart per conversation, shared by the side panel and the reply suggestions.
const carts = reactive({});
// The latest request per conversation: an older response arriving late is dropped,
// so quick clicks end on the last choice.
const latestRequests = {};
// The panel, the sales panel and the reply suggestions all load the cart when a
// conversation opens: one request in flight per conversation serves them all.
const pendingFetches = {};

export function useCatalogCart(conversationId) {
  const { isCloudFeatureEnabled } = useAccount();

  const isCatalogEnabled = computed(() =>
    isCloudFeatureEnabled(FEATURE_FLAGS.CATALOG)
  );
  const cart = computed(() => carts[toValue(conversationId)] ?? null);

  // Resolves to whether the change went through; refusals are shown as alerts.
  const run = async request => {
    const id = toValue(conversationId);
    const requestNumber = (latestRequests[id] || 0) + 1;
    latestRequests[id] = requestNumber;
    try {
      const { data } = await request(id);
      if (latestRequests[id] === requestNumber) carts[id] = data;
      return true;
    } catch (error) {
      useAlert(parseAPIErrorResponse(error));
      return false;
    }
  };

  return {
    cart,
    isCatalogEnabled,
    fetchCart: () => {
      const id = toValue(conversationId);
      pendingFetches[id] ||= run(() => CatalogCartsAPI.get(id)).finally(() => {
        delete pendingFetches[id];
      });
      return pendingFetches[id];
    },
    addItem: item => run(id => CatalogCartsAPI.addItem(id, item)),
    updateItem: (itemId, quantity) =>
      run(id => CatalogCartsAPI.updateItem(id, itemId, quantity)),
    removeItem: itemId => run(id => CatalogCartsAPI.removeItem(id, itemId)),
    sendSummary: () => run(id => CatalogCartsAPI.sendSummary(id)),
    closeCart: () => run(id => CatalogCartsAPI.close(id)),
    chooseFreight: tableId =>
      run(id => CatalogCartsAPI.chooseFreight(id, tableId)),
    refreshFreight: () => run(id => CatalogCartsAPI.refreshFreight(id)),
    applyCoupon: code => run(id => CatalogCartsAPI.applyCoupon(id, code)),
    removeCoupon: () => run(id => CatalogCartsAPI.removeCoupon(id)),
    choosePayment: payment =>
      run(id => CatalogCartsAPI.choosePayment(id, payment)),
    // The cart becomes the order and closes; resolves to the order, or null when refused.
    createOrder: async () => {
      const id = toValue(conversationId);
      try {
        const { data } = await CatalogCartsAPI.createOrder(id);
        carts[id] = null;
        return data;
      } catch (error) {
        useAlert(parseAPIErrorResponse(error));
        return null;
      }
    },
  };
}
