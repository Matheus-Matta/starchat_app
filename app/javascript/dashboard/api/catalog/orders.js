/* global axios */
import ApiClient from '../ApiClient';

class CatalogOrders extends ApiClient {
  constructor() {
    super('catalog/orders', { accountScoped: true });
  }

  get({ page, q, status, contactId } = {}) {
    return axios.get(this.url, {
      params: { page, q, status, contact_id: contactId },
    });
  }

  confirm(id) {
    return axios.post(`${this.url}/${id}/confirm`);
  }

  advance(id, step) {
    return axios.post(`${this.url}/${id}/fulfillment`, { step });
  }

  // Multipart, so a Pix or card receipt goes with the payment.
  addPayment(
    id,
    { paymentMethod, amount, tenderedAmount, reference, receipt }
  ) {
    const formData = new FormData();
    formData.append('payment_method', paymentMethod);
    formData.append('amount', amount);
    if (tenderedAmount) formData.append('tendered_amount', tenderedAmount);
    if (reference) formData.append('reference', reference);
    if (receipt) formData.append('receipt', receipt);
    return axios.post(`${this.url}/${id}/payments`, formData);
  }

  removePayment(id, paymentId) {
    return axios.delete(`${this.url}/${id}/payments/${paymentId}`);
  }

  addAttachment(id, file) {
    const formData = new FormData();
    formData.append('attachment', file);
    return axios.post(`${this.url}/${id}/attachments`, formData);
  }

  removeAttachment(id, attachmentId) {
    return axios.delete(`${this.url}/${id}/attachments/${attachmentId}`);
  }

  // Sends the customer the Mercado Pago link for Pix or credit card.
  sendPaymentLink(id, option) {
    return axios.post(`${this.url}/${id}/payment_link`, { option });
  }

  addShipment(id, shipment) {
    return axios.post(`${this.url}/${id}/shipments`, { shipment });
  }

  updateShipment(id, shipmentId, shipment) {
    return axios.patch(`${this.url}/${id}/shipments/${shipmentId}`, {
      shipment,
    });
  }

  removeShipment(id, shipmentId) {
    return axios.delete(`${this.url}/${id}/shipments/${shipmentId}`);
  }

  // Sends the customer the carrier, code and link in the order's conversation.
  notifyShipment(id, shipmentId) {
    return axios.post(`${this.url}/${id}/shipments/${shipmentId}/notify`);
  }

  cancel(id, reason) {
    return axios.post(`${this.url}/${id}/cancel`, { reason });
  }
}

export default new CatalogOrders();
