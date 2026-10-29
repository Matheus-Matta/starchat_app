/* global axios */
import ApiClient from '../ApiClient';

class CatalogWhatsappInboxes extends ApiClient {
  constructor() {
    super('catalog/whatsapp_inboxes', { accountScoped: true });
  }

  update(id, catalogId) {
    return axios.patch(`${this.url}/${id}`, { catalog_id: catalogId });
  }

  sync(id) {
    return axios.post(`${this.url}/${id}/sync`);
  }
}

export default new CatalogWhatsappInboxes();
