import ApiClient from '../ApiClient';

class CatalogServiceGroups extends ApiClient {
  constructor() {
    super('catalog/service_groups', { accountScoped: true });
  }
}

export default new CatalogServiceGroups();
