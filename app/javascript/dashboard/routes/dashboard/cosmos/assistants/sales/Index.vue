<script setup>
import { useI18n } from 'vue-i18n';
import { useAssistantSettings } from '../settings/useAssistantSettings';
import SettingsPageLayout from 'dashboard/components-next/cosmos/pageComponents/assistant/settings/SettingsPageLayout.vue';
import SalesSettings from 'dashboard/components-next/cosmos/pageComponents/assistant/settings/SalesSettings.vue';

const { t } = useI18n();
const { assistant } = useAssistantSettings();
</script>

<template>
  <SettingsPageLayout
    :heading="t('COSMOS.ASSISTANTS.SALES.TITLE')"
    :description="t('COSMOS.ASSISTANTS.SALES.DESCRIPTION')"
  >
    <SalesSettings :assistant="assistant" />
  </SettingsPageLayout>
</template>
