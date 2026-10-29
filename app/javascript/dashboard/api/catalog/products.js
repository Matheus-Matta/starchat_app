/* global axios */
import ApiClient from '../ApiClient';

class CatalogProducts extends ApiClient {
  constructor() {
    super('catalog/products', { accountScoped: true });
  }

  get(params = {}) {
    return axios.get(this.url, { params });
  }

  suggestions(id) {
    return axios.get(`${this.url}/${id}/suggestions`);
  }

  attachImages(id, files) {
    const formData = new FormData();
    files.forEach(file => formData.append('images[]', file));
    return axios.post(`${this.url}/${id}/images`, formData);
  }

  deleteImage(id, imageId) {
    return axios.delete(`${this.url}/${id}/images/${imageId}`);
  }
}

export default new CatalogProducts();
