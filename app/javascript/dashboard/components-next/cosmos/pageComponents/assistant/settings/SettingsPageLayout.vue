<script setup>
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import PageLayout from 'dashboard/components-next/cosmos/PageLayout.vue';
import SettingsHeader from 'dashboard/components-next/cosmos/pageComponents/settings/SettingsHeader.vue';
import VerticalTabs from 'dashboard/components-next/vertical-tabs/VerticalTabs.vue';

defineProps({
  heading: {
    type: String,
    required: true,
  },
  description: {
    type: String,
    default: '',
  },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const { isCloudFeatureEnabled } = useAccount();
// Only the Cosmos v2 agent sells from the catalog.
const isSalesAvailable = computed(
  () =>
    isCloudFeatureEnabled(FEATURE_FLAGS.CATALOG) &&
    isCloudFeatureEnabled(FEATURE_FLAGS.COSMOS_V2)
);

const uiFlags = useMapGetter('cosmosAssistants/getUIFlags');
const isFetching = computed(() => uiFlags.value.fetchingItem);

const tabs = computed(() => {
  const items = [
    {
      id: 'cosmos_assistants_settings_index',
      icon: 'i-lucide-settings',
      label: t('COSMOS.ASSISTANTS.SETTINGS.BASIC_SETTINGS.TITLE'),
    },
    {
      id: 'cosmos_assistants_settings_system_index',
      icon: 'i-lucide-sliders-horizontal',
      label: t('COSMOS.ASSISTANTS.SETTINGS.SYSTEM_SETTINGS.TITLE'),
    },
    {
      id: 'cosmos_assistants_settings_audience_index',
      icon: 'i-lucide-users',
      label: t('COSMOS.ASSISTANTS.SETTINGS.AUDIENCE.TITLE'),
    },
    {
      id: 'cosmos_assistants_settings_schedule_index',
      icon: 'i-lucide-calendar-clock',
      label: t('COSMOS.ASSISTANTS.SETTINGS.SCHEDULE.TITLE'),
    },
    {
      id: 'cosmos_assistants_supervision_index',
      icon: 'i-lucide-eye',
      label: t('COSMOS.ASSISTANTS.SUPERVISION_RULES.TITLE'),
    },
  ];

  if (isSalesAvailable.value) {
    items.push({
      id: 'cosmos_assistants_sales_index',
      icon: 'i-lucide-shopping-bag',
      label: t('COSMOS.ASSISTANTS.SALES.TITLE'),
    });
  }

  items.push(
    {
      id: 'cosmos_assistants_guardrails_index',
      icon: 'i-lucide-shield-check',
      label: t(
        'COSMOS.ASSISTANTS.SETTINGS.CONTROL_ITEMS.OPTIONS.GUARDRAILS.TITLE'
      ),
    },
    {
      id: 'cosmos_assistants_guidelines_index',
      icon: 'i-lucide-message-square-text',
      label: t(
        'COSMOS.ASSISTANTS.SETTINGS.CONTROL_ITEMS.OPTIONS.RESPONSE_GUIDELINES.TITLE'
      ),
    }
  );

  return items;
});

const activeTab = computed({
  get: () => route.name,
  set: name =>
    router.push({
      name,
      params: {
        accountId: route.params.accountId,
        assistantId: route.params.assistantId,
      },
    }),
});
</script>

<template>
  <PageLayout
    :header-title="t('COSMOS.ASSISTANTS.SETTINGS.HEADER')"
    :is-fetching="isFetching"
    :show-know-more="false"
    :show-pagination-footer="false"
  >
    <template #body>
      <VerticalTabs
        v-model="activeTab"
        :tabs="tabs"
        content-class="max-w-[45rem] pb-24 lg:pb-8"
      >
        <template #[activeTab]>
          <div class="flex flex-col w-full gap-6">
            <SettingsHeader :heading="heading" :description="description" />
            <slot />
          </div>
        </template>
      </VerticalTabs>
    </template>
  </PageLayout>
</template>
