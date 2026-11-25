/* global axios */
import ApiClient from '../ApiClient';

class CatalogWhatsappInboxes extends ApiClient {
  constructor() {
    super('catalog/whatsapp_inboxes', { accountScoped: true });
  }

  // enabled: true creates or connects the Meta catalog; catalog_product_url sets the item links.
  update(id, params) {
    return axios.patch(`${this.url}/${id}`, params);
  }

  sync(id) {
    return axios.post(`${this.url}/${id}/sync`);
  }
}

export default new CatalogWhatsappInboxes();
