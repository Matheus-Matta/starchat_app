<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// Each part of the supervision turns on and off on its own. The alert options only
// matter while the agents' messages are analysed, and are on until turned off.
const props = defineProps({
  assistant: {
    type: Object,
    default: () => ({}),
  },
});

const { t } = useI18n();
const store = useStore();
const savingKey = ref(null);

const OPTIONS = [
  { key: 'feature_supervision', i18n: 'ANALYSIS', default: false },
  { key: 'supervision_popup', i18n: 'POPUP', default: true, alert: true },
  { key: 'supervision_bell', i18n: 'BELL', default: true, alert: true },
  {
    key: 'supervision_better_reply',
    i18n: 'BETTER_REPLY',
    default: true,
    alert: true,
  },
  { key: 'feature_auto_reply_suggestion', i18n: 'AUTO_REPLY', default: false },
];

const config = computed(() => props.assistant?.config || {});
const isAnalysisOn = computed(() => !!config.value.feature_supervision);

const valueOf = option => config.value[option.key] ?? option.default;

const options = computed(() =>
  OPTIONS.map(option => ({
    ...option,
    value: valueOf(option),
    disabled: option.alert && !isAnalysisOn.value,
  }))
);

const toggle = async (option, value) => {
  savingKey.value = option.key;
  try {
    // The API merges this into the assistant config, keeping the other settings.
    await store.dispatch('cosmosAssistants/update', {
      id: props.assistant.id,
      assistant: { config: { [option.key]: value } },
    });
    useAlert(t('COSMOS.ASSISTANTS.SUPERVISION_RULES.SETTINGS.SAVED'));
  } catch {
    useAlert(t('COSMOS.ASSISTANTS.SUPERVISION_RULES.SETTINGS.ERROR'));
  } finally {
    savingKey.value = null;
  }
};
</script>

<template>
  <div
    class="flex flex-col gap-4 p-4 mb-6 rounded-xl border border-n-weak bg-n-alpha-1"
  >
    <div
      v-for="option in options"
      :key="option.key"
      class="flex items-start justify-between gap-4"
      :class="{
        'opacity-50': option.disabled,
        'ltr:pl-4 rtl:pr-4': option.alert,
      }"
    >
      <div class="flex flex-col gap-0.5">
        <span class="text-sm font-medium text-n-slate-12">
          {{
            t(
              `COSMOS.ASSISTANTS.SUPERVISION_RULES.SETTINGS.${option.i18n}.TITLE`
            )
          }}
        </span>
        <span class="text-sm text-n-slate-11">
          {{
            t(
              `COSMOS.ASSISTANTS.SUPERVISION_RULES.SETTINGS.${option.i18n}.DESCRIPTION`
            )
          }}
        </span>
      </div>
      <Switch
        :model-value="option.value"
        :aria-label="
          t(`COSMOS.ASSISTANTS.SUPERVISION_RULES.SETTINGS.${option.i18n}.TITLE`)
        "
        :class="{ 'pointer-events-none': option.disabled || savingKey }"
        @update:model-value="value => toggle(option, value)"
      />
    </div>
  </div>
</template>
