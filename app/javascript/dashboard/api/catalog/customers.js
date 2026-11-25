/* global axios */
import ApiClient from '../ApiClient';

// What selling to a contact needs: person type, CPF or CNPJ and addresses.
class CatalogCustomers extends ApiClient {
  constructor() {
    super('contacts', { accountScoped: true });
  }

  get(contactId) {
    return axios.get(`${this.url}/${contactId}/catalog_customer`);
  }

  update(contactId, profile) {
    return axios.patch(`${this.url}/${contactId}/catalog_customer`, {
      catalog_customer: profile,
    });
  }

  createAddress(contactId, address) {
    return axios.post(`${this.url}/${contactId}/catalog_addresses`, {
      catalog_address: address,
    });
  }

  updateAddress(contactId, addressId, address) {
    return axios.patch(
      `${this.url}/${contactId}/catalog_addresses/${addressId}`,
      { catalog_address: address }
    );
  }

  deleteAddress(contactId, addressId) {
    return axios.delete(
      `${this.url}/${contactId}/catalog_addresses/${addressId}`
    );
  }
}

export default new CatalogCustomers();
