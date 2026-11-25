/* global axios */
import ApiClient from '../ApiClient';

class CatalogProducts extends ApiClient {
  constructor() {
    super('catalog/products', { accountScoped: true });
  }

  get(params = {}, { signal } = {}) {
    return axios.get(this.url, { params, signal });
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

  attachVariantImage(id, variantId, file) {
    const formData = new FormData();
    formData.append('image', file);
    return axios.post(
      `${this.url}/${id}/variants/${variantId}/image`,
      formData
    );
  }

  deleteVariantImage(id, variantId) {
    return axios.delete(`${this.url}/${id}/variants/${variantId}/image`);
  }
}

export default new CatalogProducts();
