/* global axios */
import ApiClient from '../ApiClient';

class CatalogZipCodes extends ApiClient {
  constructor() {
    super('catalog/zip_codes', { accountScoped: true });
  }

  // The street, district, city and state of a CEP.
  lookup(zipCode) {
    return axios.get(`${this.url}/${zipCode.replace(/\D/g, '')}`);
  }
}

export default new CatalogZipCodes();
