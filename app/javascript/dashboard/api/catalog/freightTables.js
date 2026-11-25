/* global axios */
import ApiClient from '../ApiClient';

class CatalogFreightTables extends ApiClient {
  constructor() {
    super('catalog/freight_tables', { accountScoped: true });
  }

  // Every active table's quote for the CEP: value and lead time, or why it doesn't deliver.
  quote(zipCode) {
    return axios.get(`${this.url}/quote`, { params: { zip_code: zipCode } });
  }
}

export default new CatalogFreightTables();
