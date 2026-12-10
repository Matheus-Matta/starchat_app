/* global axios */
import ApiClient from '../ApiClient';

class CatalogCarts extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  cartUrl(conversationId) {
    return `${this.url}/${conversationId}/catalog_cart`;
  }

  get(conversationId) {
    return axios.get(this.cartUrl(conversationId));
  }

  addItem(conversationId, { variantId, quantity = 1, parentItemId }) {
    return axios.post(`${this.cartUrl(conversationId)}/items`, {
      variant_id: variantId,
      quantity,
      parent_item_id: parentItemId,
    });
  }

  updateItem(conversationId, itemId, quantity) {
    return axios.patch(`${this.cartUrl(conversationId)}/items/${itemId}`, {
      quantity,
    });
  }

  removeItem(conversationId, itemId) {
    return axios.delete(`${this.cartUrl(conversationId)}/items/${itemId}`);
  }

  sendSummary(conversationId) {
    return axios.post(`${this.cartUrl(conversationId)}/send_summary`);
  }

  sendProducts(conversationId, variantIds, text) {
    return axios.post(`${this.cartUrl(conversationId)}/send_products`, {
      variant_ids: variantIds,
      text,
    });
  }

  // Opens the WhatsApp catalog where the inbox has one; elsewhere, lists these products.
  sendCatalog(conversationId, variantIds) {
    return axios.post(`${this.cartUrl(conversationId)}/send_products`, {
      variant_ids: variantIds,
      whole_catalog: true,
    });
  }

  chooseFreight(conversationId, tableId) {
    return axios.post(`${this.cartUrl(conversationId)}/choose_freight`, {
      table_id: tableId,
    });
  }

  choosePayment(conversationId, { paymentMethod, payOnDelivery, changeFor }) {
    return axios.post(`${this.cartUrl(conversationId)}/choose_payment`, {
      payment_method: paymentMethod,
      pay_on_delivery: payOnDelivery,
      change_for: changeFor,
    });
  }

  applyCoupon(conversationId, code) {
    return axios.post(`${this.cartUrl(conversationId)}/coupon`, { code });
  }

  removeCoupon(conversationId) {
    return axios.delete(`${this.cartUrl(conversationId)}/coupon`);
  }

  refreshFreight(conversationId) {
    return axios.post(`${this.cartUrl(conversationId)}/refresh_freight`);
  }

  createOrder(conversationId) {
    return axios.post(`${this.cartUrl(conversationId)}/create_order`);
  }

  close(conversationId) {
    return axios.post(`${this.cartUrl(conversationId)}/close`);
  }
}

export default new CatalogCarts();
