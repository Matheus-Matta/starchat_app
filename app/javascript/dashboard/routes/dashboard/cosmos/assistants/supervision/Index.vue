<script setup>
import AssistantRulesPage from 'dashboard/components-next/cosmos/pageComponents/assistant/settings/AssistantRulesPage.vue';
import SupervisionSettings from 'dashboard/components-next/cosmos/pageComponents/assistant/settings/SupervisionSettings.vue';

const EXAMPLE_KEYS = [
  'GREET_BY_NAME',
  'NO_DELIVERY_PROMISES',
  'NO_EXTERNAL_PAYMENT',
  'POLITE_LANGUAGE',
  'NO_UNAUTHORIZED_DISCOUNT',
  'OFFER_COMPLEMENTS',
  'CONFIRM_ORDER_SUMMARY',
];
</script>

<template>
  <AssistantRulesPage
    field="supervision_rules"
    i18n-key="SUPERVISION_RULES"
    :example-keys="EXAMPLE_KEYS"
    examples-i18n-prefix="COSMOS.ASSISTANTS.SUPERVISION_RULES.EXAMPLES"
  >
    <template #top="{ assistant }">
      <SupervisionSettings :assistant="assistant" />
    </template>
  </AssistantRulesPage>
</template>
