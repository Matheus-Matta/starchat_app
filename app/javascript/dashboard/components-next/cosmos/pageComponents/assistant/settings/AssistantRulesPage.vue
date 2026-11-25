<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { picoSearch } from '@chatwoot/pico-search';
import { useStore } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useAssistantSettings } from 'dashboard/routes/dashboard/cosmos/assistants/settings/useAssistantSettings';
import Input from 'dashboard/components-next/input/Input.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import SettingsPageLayout from 'dashboard/components-next/cosmos/pageComponents/assistant/settings/SettingsPageLayout.vue';
import SuggestedRules from 'dashboard/components-next/cosmos/assistant/SuggestedRules.vue';
import AddNewRulesInput from 'dashboard/components-next/cosmos/assistant/AddNewRulesInput.vue';
import AddNewRulesDialog from 'dashboard/components-next/cosmos/assistant/AddNewRulesDialog.vue';
import RuleCard from 'dashboard/components-next/cosmos/assistant/RuleCard.vue';
import BulkSelectBar from 'dashboard/components-next/cosmos/assistant/BulkSelectBar.vue';

// Shared page for the assistant's list-of-rules settings (guardrails, response
// guidelines and supervision rules): each stores a string array on the assistant.
const props = defineProps({
  // Assistant attribute holding the rules, e.g. `guardrails`.
  field: { type: String, required: true },
  // i18n namespace under COSMOS.ASSISTANTS, e.g. `GUARDRAILS`.
  i18nKey: { type: String, required: true },
  // The example rules offered, as keys under `examplesI18nPrefix`.
  exampleKeys: {
    type: Array,
    default: () => [
      'BLOCK_SENSITIVE_DATA',
      'REJECT_OFFENSIVE_LANGUAGE',
      'DEFLECT_LEGAL_MEDICAL',
    ],
  },
  examplesI18nPrefix: {
    type: String,
    default: 'COSMOS.ASSISTANTS.RULE_EXAMPLES',
  },
});

const { t } = useI18n();
const store = useStore();
const { uiSettings, updateUISettings } = useUISettings();
const { assistantId, assistant } = useAssistantSettings();

const tr = (key, params) =>
  t(`COSMOS.ASSISTANTS.${props.i18nKey}.${key}`, params);
const suggestionsSetting = computed(() => `show_${props.field}_suggestions`);

const searchQuery = ref('');
const newInlineRule = ref('');
const newDialogRule = ref('');

const rulesContent = computed(() => assistant.value?.[props.field] || []);

const displayRules = computed(() =>
  rulesContent.value.map((content, idx) => ({ id: idx, content }))
);

const rulesExample = computed(() =>
  props.exampleKeys.map((key, idx) => ({
    id: idx + 1,
    content: t(`${props.examplesI18nPrefix}.${key}`),
  }))
);

const filteredRules = computed(() => {
  const query = searchQuery.value.trim();
  if (!query) return displayRules.value;
  return picoSearch(displayRules.value, query, ['content']);
});

const shouldShowSuggestedRules = computed(
  () => uiSettings.value?.[suggestionsSetting.value] !== false
);

const closeSuggestedRules = () => {
  updateUISettings({ [suggestionsSetting.value]: false });
};

const bulkSelectedIds = ref(new Set());
const hoveredCard = ref(null);

watch(assistantId, () => {
  bulkSelectedIds.value = new Set();
  hoveredCard.value = null;
});

const handleRuleSelect = id => {
  const selected = new Set(bulkSelectedIds.value);
  selected[selected.has(id) ? 'delete' : 'add'](id);
  bulkSelectedIds.value = selected;
};

const handleRuleHover = (isHovered, id) => {
  hoveredCard.value = isHovered ? id : null;
};

const buildSelectedCountLabel = computed(() => {
  const count = displayRules.value.length;
  const isAllSelected = bulkSelectedIds.value.size === count && count > 0;
  return isAllSelected
    ? tr('BULK_ACTION.UNSELECT_ALL', { count })
    : tr('BULK_ACTION.SELECT_ALL', { count });
});

const selectedCountLabel = computed(() =>
  tr('BULK_ACTION.SELECTED', { count: bulkSelectedIds.value.size })
);

const saveRules = async (list, apiKey) => {
  try {
    await store.dispatch('cosmosAssistants/update', {
      id: assistantId.value,
      assistant: { [props.field]: list },
    });
    useAlert(tr(`API.${apiKey}.SUCCESS`));
    return true;
  } catch {
    useAlert(tr(`API.${apiKey}.ERROR`));
    return false;
  }
};

const addRule = content => saveRules([...rulesContent.value, content], 'ADD');

const editRule = ({ id, content }) => {
  const updated = [...rulesContent.value];
  updated[id] = content;
  return saveRules(updated, 'UPDATE');
};

const deleteRule = id =>
  saveRules(
    rulesContent.value.filter((_, idx) => idx !== id),
    'DELETE'
  );

const bulkDeleteRules = async () => {
  if (bulkSelectedIds.value.size === 0) return;
  const updated = rulesContent.value.filter(
    (_, idx) => !bulkSelectedIds.value.has(idx)
  );
  if (await saveRules(updated, 'DELETE')) bulkSelectedIds.value = new Set();
};

const addAllExample = () => {
  updateUISettings({ [suggestionsSetting.value]: false });
  const exampleContents = rulesExample.value.map(example => example.content);
  return saveRules([...rulesContent.value, ...exampleContents], 'ADD');
};
</script>

<template>
  <SettingsPageLayout :heading="tr('TITLE')" :description="tr('DESCRIPTION')">
    <slot name="top" :assistant="assistant" />
    <SuggestedRules
      v-if="shouldShowSuggestedRules"
      :title="tr('ADD.SUGGESTED.TITLE')"
      :items="rulesExample"
      @add="addAllExample"
      @close="closeSuggestedRules"
    >
      <template #default="{ item }">
        <div class="flex items-center justify-between w-full">
          <span class="text-sm text-n-slate-12">
            {{ item.content }}
          </span>
          <Button
            :label="tr('ADD.SUGGESTED.ADD_SINGLE')"
            ghost
            xs
            slate
            class="!text-sm !text-n-slate-11 flex-shrink-0"
            @click="addRule(item.content)"
          />
        </div>
      </template>
    </SuggestedRules>
    <div class="flex flex-col gap-4">
      <div class="flex justify-between items-center">
        <BulkSelectBar
          v-model="bulkSelectedIds"
          :all-items="displayRules"
          :select-all-label="buildSelectedCountLabel"
          :selected-count-label="selectedCountLabel"
          :delete-label="tr('BULK_ACTION.BULK_DELETE_BUTTON')"
          @bulk-delete="bulkDeleteRules"
        >
          <template #default-actions>
            <AddNewRulesDialog
              v-model="newDialogRule"
              :placeholder="tr('ADD.NEW.PLACEHOLDER')"
              :button-label="tr('ADD.NEW.TITLE')"
              :confirm-label="tr('ADD.NEW.CREATE')"
              :cancel-label="tr('ADD.NEW.CANCEL')"
              @add="addRule"
            />
          </template>
        </BulkSelectBar>
        <div
          v-if="displayRules.length && bulkSelectedIds.size === 0"
          class="max-w-[22.5rem] w-full min-w-0"
        >
          <Input
            v-model="searchQuery"
            :placeholder="tr('LIST.SEARCH_PLACEHOLDER')"
          />
        </div>
      </div>
      <div v-if="displayRules.length === 0" class="mt-1 mb-2">
        <span class="text-n-slate-11 text-sm">
          {{ tr('EMPTY_MESSAGE') }}
        </span>
      </div>
      <div v-else-if="filteredRules.length === 0" class="mt-1 mb-2">
        <span class="text-n-slate-11 text-sm">
          {{ tr('SEARCH_EMPTY_MESSAGE') }}
        </span>
      </div>
      <div v-else class="flex flex-col gap-2">
        <RuleCard
          v-for="rule in filteredRules"
          :id="rule.id"
          :key="rule.id"
          :content="rule.content"
          :is-selected="bulkSelectedIds.has(rule.id)"
          :selectable="hoveredCard === rule.id || bulkSelectedIds.size > 0"
          @select="handleRuleSelect"
          @edit="editRule"
          @delete="deleteRule"
          @hover="isHovered => handleRuleHover(isHovered, rule.id)"
        />
      </div>
      <AddNewRulesInput
        v-model="newInlineRule"
        :placeholder="tr('ADD.SUGGESTED.PLACEHOLDER')"
        :label="tr('ADD.SUGGESTED.SAVE')"
        @add="addRule"
      />
    </div>
  </SettingsPageLayout>
</template>
