import ApiClient from '../ApiClient';

class CatalogRules extends ApiClient {
  constructor() {
    super('catalog/rules', { accountScoped: true });
  }
}

export default new CatalogRules();
