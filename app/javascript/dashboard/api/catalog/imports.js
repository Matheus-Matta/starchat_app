/* global axios */
import ApiClient from '../ApiClient';

class CatalogImports extends ApiClient {
  constructor() {
    super('catalog/imports', { accountScoped: true });
  }

  // The whole catalog as the spreadsheet the import reads back.
  exportWorkbook() {
    return axios.get(this.url.replace('/imports', '/export'), {
      responseType: 'blob',
    });
  }

  // Fills, in the background, the CPF/CNPJ of contacts and orders that came without one.
  backfillDocuments() {
    return axios.post(
      this.url.replace('/imports', '/customer_documents/backfill')
    );
  }

  create(file) {
    const formData = new FormData();
    formData.append('import_file', file);
    return axios.post(this.url, formData);
  }
}

export default new CatalogImports();
