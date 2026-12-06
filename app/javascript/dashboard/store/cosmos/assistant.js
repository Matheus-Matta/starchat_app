import CosmosAssistantAPI from 'dashboard/api/cosmos/assistant';
import { createStore } from '../storeFactory';
import { throwErrorMessage } from 'dashboard/store/utils/api';

export default createStore({
  name: 'CosmosAssistant',
  API: CosmosAssistantAPI,
  actions: mutationTypes => ({
    uploadAvatar: async ({ commit }, { id, file }) => {
      try {
        const { data } = await CosmosAssistantAPI.uploadAvatar(id, file);
        commit(mutationTypes.EDIT, data);
      } catch (error) {
        throwErrorMessage(error);
      }
    },
    deleteAvatar: async ({ commit }, id) => {
      try {
        const { data } = await CosmosAssistantAPI.deleteAvatar(id);
        commit(mutationTypes.EDIT, data);
      } catch (error) {
        throwErrorMessage(error);
      }
    },
  }),
});
