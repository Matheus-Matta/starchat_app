/* global axios */
import ApiClient from '../ApiClient';

class CatalogImports extends ApiClient {
  constructor() {
    super('catalog/imports', { accountScoped: true });
  }

  create(file) {
    const formData = new FormData();
    formData.append('import_file', file);
    return axios.post(this.url, formData);
  }
}

export default new CatalogImports();
