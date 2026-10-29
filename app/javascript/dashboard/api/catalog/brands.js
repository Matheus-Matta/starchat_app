import ApiClient from '../ApiClient';

class CatalogBrands extends ApiClient {
  constructor() {
    super('catalog/brands', { accountScoped: true });
  }
}

export default new CatalogBrands();
