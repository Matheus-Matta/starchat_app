import ApiClient from '../ApiClient';

class CosmosAgentSessions extends ApiClient {
  constructor() {
    super('cosmos/agent_sessions', { accountScoped: true });
  }
}

export default new CosmosAgentSessions();
