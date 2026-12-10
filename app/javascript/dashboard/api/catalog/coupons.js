import ApiClient from '../ApiClient';

class CatalogCoupons extends ApiClient {
  constructor() {
    super('catalog/coupons', { accountScoped: true });
  }
}

export default new CatalogCoupons();
