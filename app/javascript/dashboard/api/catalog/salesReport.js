/* global axios */
import ApiClient from '../ApiClient';

// The catalog sales report. params: { since, until, timezone, seller_id, inbox_id, team_id, source, payment_method, category_id }
class CatalogSalesReport extends ApiClient {
  constructor() {
    super('catalog/sales_report', { accountScoped: true });
  }

  get(params, { signal } = {}) {
    return axios.get(this.url, { params, signal });
  }

  // Every row of one breakdown (by_category, top_products...), without the top limit.
  breakdown(name, params, { signal } = {}) {
    return axios.get(`${this.url}/breakdown`, {
      params: { ...params, name },
      signal,
    });
  }

  export(params) {
    return axios.get(`${this.url}/export`, { params });
  }
}

export default new CatalogSalesReport();
