<script setup>
import { reactive, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useVuelidate } from '@vuelidate/core';
import { required, minLength } from '@vuelidate/validators';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Editor from 'dashboard/components-next/Editor/Editor.vue';

const props = defineProps({
  assistant: {
    type: Object,
    default: () => ({}),
  },
});

const emit = defineEmits(['submit', 'uploadAvatar', 'deleteAvatar']);

const { t } = useI18n();
const { isCloudFeatureEnabled } = useAccount();
// Only the Cosmos v2 agent has the catalog tools.
const isCatalogEnabled = computed(
  () =>
    isCloudFeatureEnabled(FEATURE_FLAGS.CATALOG) &&
    isCloudFeatureEnabled(FEATURE_FLAGS.COSMOS_V2)
);

const initialState = {
  name: '',
  description: '',
  productName: '',
  features: {
    conversationFaqs: false,
    memories: false,
    citations: false,
    contactAttributes: false,
    catalogSales: false,
  },
};

const state = reactive({ ...initialState });

const validationRules = {
  name: { required, minLength: minLength(1) },
  description: { required, minLength: minLength(1) },
  productName: { required, minLength: minLength(1) },
};

const v$ = useVuelidate(validationRules, state);

const getErrorMessage = field => {
  return v$.value[field].$error ? v$.value[field].$errors[0].$message : '';
};

const formErrors = computed(() => ({
  name: getErrorMessage('name'),
  description: getErrorMessage('description'),
  productName: getErrorMessage('productName'),
}));

const updateStateFromAssistant = assistant => {
  const { config = {} } = assistant;
  state.name = assistant.name;
  state.description = assistant.description;
  state.productName = config.product_name;
  state.features = {
    conversationFaqs: config.feature_faq || false,
    memories: config.feature_memory || false,
    citations: config.feature_citation || false,
    contactAttributes: config.feature_contact_attributes || false,
    catalogSales: config.feature_catalog_sales || false,
  };
};

const handleBasicInfoUpdate = async () => {
  const result = await Promise.all([
    v$.value.name.$validate(),
    v$.value.description.$validate(),
    v$.value.productName.$validate(),
  ]).then(results => results.every(Boolean));
  if (!result) return;

  const payload = {
    name: state.name,
    description: state.description,
    config: {
      ...props.assistant.config,
      product_name: state.productName,
      feature_faq: state.features.conversationFaqs,
      feature_memory: state.features.memories,
      feature_citation: state.features.citations,
      feature_contact_attributes: state.features.contactAttributes,
      ...(isCatalogEnabled.value && {
        feature_catalog_sales: state.features.catalogSales,
      }),
    },
  };

  emit('submit', payload);
};

// Watch the id, not the record, so saving the avatar keeps unsaved edits in the other fields.
watch(
  () => props.assistant.id,
  () => updateStateFromAssistant(props.assistant),
  { immediate: true }
);
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-col gap-2">
      <div class="flex items-center gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('COSMOS.ASSISTANTS.FORM.AVATAR.LABEL') }}
        </span>
        <Icon
          v-tooltip.right="{
            content: t('COSMOS.ASSISTANTS.FORM.AVATAR.HELP_TEXT'),
            popperClass: 'max-w-80',
          }"
          icon="i-lucide-info"
          class="size-3.5 text-n-slate-11"
        />
      </div>
      <Avatar
        :src="assistant.avatar_url || ''"
        :name="assistant.name || ''"
        :size="72"
        icon-name="i-woot-cosmos"
        allow-upload
        @upload="emit('uploadAvatar', $event)"
        @delete="emit('deleteAvatar')"
      />
    </div>

    <Input
      v-model="state.name"
      :label="t('COSMOS.ASSISTANTS.FORM.NAME.LABEL')"
      :placeholder="t('COSMOS.ASSISTANTS.FORM.NAME.PLACEHOLDER')"
      :message="formErrors.name"
      :message-type="formErrors.name ? 'error' : 'info'"
    />

    <Input
      v-model="state.productName"
      :label="t('COSMOS.ASSISTANTS.FORM.PRODUCT_NAME.LABEL')"
      :placeholder="t('COSMOS.ASSISTANTS.FORM.PRODUCT_NAME.PLACEHOLDER')"
      :message="formErrors.productName"
      :message-type="formErrors.productName ? 'error' : 'info'"
    />

    <Editor
      v-model="state.description"
      :max-length="500"
      :label="t('COSMOS.ASSISTANTS.FORM.DESCRIPTION.LABEL')"
      :placeholder="t('COSMOS.ASSISTANTS.FORM.DESCRIPTION.PLACEHOLDER')"
      :message="formErrors.description"
      :message-type="formErrors.description ? 'error' : 'info'"
      class="z-0"
    />

    <div class="flex flex-col gap-2">
      <label class="text-sm font-medium text-n-slate-12">
        {{ t('COSMOS.ASSISTANTS.FORM.FEATURES.TITLE') }}
      </label>
      <div class="flex flex-col gap-2">
        <label class="flex items-center gap-2">
          <input v-model="state.features.conversationFaqs" type="checkbox" />
          {{ t('COSMOS.ASSISTANTS.FORM.FEATURES.ALLOW_CONVERSATION_FAQS') }}
        </label>
        <label class="flex items-center gap-2">
          <input v-model="state.features.memories" type="checkbox" />
          {{ t('COSMOS.ASSISTANTS.FORM.FEATURES.ALLOW_MEMORIES') }}
        </label>
        <label class="flex items-center gap-2">
          <input v-model="state.features.citations" type="checkbox" />
          {{ t('COSMOS.ASSISTANTS.FORM.FEATURES.ALLOW_CITATIONS') }}
        </label>
        <label class="flex items-center gap-2">
          <input v-model="state.features.contactAttributes" type="checkbox" />
          {{ t('COSMOS.ASSISTANTS.FORM.FEATURES.ALLOW_CONTACT_ATTRIBUTES') }}
        </label>
        <label v-if="isCatalogEnabled" class="flex items-center gap-2">
          <input v-model="state.features.catalogSales" type="checkbox" />
          {{ t('COSMOS.ASSISTANTS.FORM.FEATURES.ALLOW_CATALOG_SALES') }}
        </label>
      </div>
    </div>

    <div>
      <Button
        :label="t('COSMOS.ASSISTANTS.FORM.UPDATE')"
        @click="handleBasicInfoUpdate"
      />
    </div>
  </div>
</template>
