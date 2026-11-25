/* global axios */
import ApiClient from '../ApiClient';

class CatalogPaymentOptions extends ApiClient {
  constructor() {
    super('catalog/payment_options', { accountScoped: true });
  }

  get() {
    return axios.get(this.url);
  }

  // options: { pix: { enabled, label }, credit_card: { enabled, label, max_installments }, on_delivery: { enabled, label } }
  update(options) {
    return axios.patch(this.url, { options });
  }
}

export default new CatalogPaymentOptions();
