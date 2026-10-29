/* global axios */
import ApiClient from '../ApiClient';

class CatalogWhatsappInboxes extends ApiClient {
  constructor() {
    super('catalog/whatsapp_inboxes', { accountScoped: true });
  }

  update(id, { catalogId, productUrl }) {
    return axios.patch(`${this.url}/${id}`, {
      catalog_id: catalogId,
      catalog_product_url: productUrl,
    });
  }

  sync(id) {
    return axios.post(`${this.url}/${id}/sync`);
  }
}

export default new CatalogWhatsappInboxes();
