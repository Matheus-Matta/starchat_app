import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store.js';

export function useAssistantSwitcher() {
  const route = useRoute();
  const router = useRouter();
  const store = useStore();

  const fetchDataForRoute = async (routeName, assistantId) => {
    const dataFetchMap = {
      cosmos_assistants_documents_index: async () => {
        await store.dispatch('cosmosDocuments/get', { assistantId });
      },
      cosmos_assistants_scenarios_index: async () => {
        await store.dispatch('cosmosScenarios/get', { assistantId });
      },
      cosmos_assistants_playground_index: () => {
        // Playground doesn't need pre-fetching, it loads on interaction
      },
      cosmos_assistants_inboxes_index: async () => {
        await store.dispatch('cosmosInboxes/get', { assistantId });
      },
      cosmos_assistants_settings_index: async () => {
        await store.dispatch('cosmosAssistants/show', assistantId);
      },
    };

    const fetchFn = dataFetchMap[routeName];
    if (fetchFn) {
      await fetchFn();
    }
  };

  const switchAssistant = async assistant => {
    const targetRouteName = route.name || 'cosmos_assistants_overview_index';

    await fetchDataForRoute(targetRouteName, assistant.id);

    await router.push({
      name: targetRouteName,
      params: {
        accountId: route.params.accountId,
        assistantId: assistant.id,
      },
    });
  };

  return { switchAssistant };
}
