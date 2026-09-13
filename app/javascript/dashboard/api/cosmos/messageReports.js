import ApiClient from '../ApiClient';

class MessageReports extends ApiClient {
  constructor() {
    super('cosmos/message_reports', { accountScoped: true });
  }
}

export default new MessageReports();
