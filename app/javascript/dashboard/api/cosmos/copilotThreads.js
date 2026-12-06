/* global axios */
import ApiClient from '../ApiClient';

class CosmosThreads extends ApiClient {
  constructor() {
    super('cosmos/copilot_threads', { accountScoped: true });
  }

  // The admin's thread where Cosmos writes the supervision alerts of an assistant.
  getSupervisionThread(assistantId) {
    return axios.get(this.url, {
      params: { thread_type: 'supervision', assistant_id: assistantId },
    });
  }

  get({ page = 1 } = {}) {
    return axios.get(this.url, { params: { page } });
  }

  stop(threadId) {
    return axios.post(`${this.url}/${threadId}/stop`);
  }
}

export default new CosmosThreads();
