/* global axios */
import ApiClient from '../ApiClient';

class CatalogContactCarts extends ApiClient {
  constructor() {
    super('contacts', { accountScoped: true });
  }

  get(contactId) {
    return axios.get(`${this.url}/${contactId}/catalog_carts`);
  }
}

export default new CatalogContactCarts();
