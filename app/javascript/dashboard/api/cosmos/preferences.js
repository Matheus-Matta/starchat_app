/* global axios */
import ApiClient from '../ApiClient';

class CosmosPreferences extends ApiClient {
  constructor() {
    super('cosmos/preferences', { accountScoped: true });
  }

  update(data) {
    return axios.patch(this.url, data);
  }
}

export default new CosmosPreferences();
