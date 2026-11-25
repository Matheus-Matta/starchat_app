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
}

export default new CosmosThreads();
