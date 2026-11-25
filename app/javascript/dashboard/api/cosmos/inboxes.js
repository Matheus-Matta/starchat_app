/* global axios */
import ApiClient from '../ApiClient';

class CosmosInboxes extends ApiClient {
  constructor() {
    super('cosmos/assistants', { accountScoped: true });
  }

  get({ assistantId, signal } = {}) {
    return axios.get(`${this.url}/${assistantId}/inboxes`, { signal });
  }

  create(params = {}) {
    const { assistantId, inboxId } = params;
    return axios.post(`${this.url}/${assistantId}/inboxes`, {
      inbox: { inbox_id: inboxId },
    });
  }

  delete(params = {}) {
    const { assistantId, inboxId } = params;
    return axios.delete(`${this.url}/${assistantId}/inboxes/${inboxId}`);
  }
}

export default new CosmosInboxes();
