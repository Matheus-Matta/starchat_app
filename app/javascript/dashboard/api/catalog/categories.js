import ApiClient from '../ApiClient';

class CatalogCategories extends ApiClient {
  constructor() {
    super('catalog/categories', { accountScoped: true });
  }
}

export default new CatalogCategories();
