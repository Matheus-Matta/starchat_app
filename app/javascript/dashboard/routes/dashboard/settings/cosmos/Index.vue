<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CosmosPreferencesAPI from 'dashboard/api/cosmos/preferences';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import SectionLayout from '../account/components/SectionLayout.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

const { t } = useI18n();
const { isCloudFeatureEnabled } = useAccount();
// The sales options only matter to accounts that sell from the catalog.
const isCatalogEnabled = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.CATALOG)
);

const isLoading = ref(true);
const isSavingKey = ref(false);
const apiKeyConfigured = ref(false);
const apiKey = ref('');
const features = ref([]);
const selectedModels = ref({});
const sendProductPhotos = ref(false);

// The API only lists the features an account may override.
const featureGroups = computed(() =>
  [
    {
      key: 'customer',
      title: t('COSMOS_SETTINGS.MODEL_CONFIG.CUSTOMER_FEATURES'),
      features: features.value,
    },
  ].filter(group => group.features.length)
);

const modelLabel = (feature, modelId) => {
  const model = feature.models.find(({ id }) => id === modelId);
  return model?.display_name || modelId;
};

const modelOptions = feature => [
  {
    value: '',
    label: t('COSMOS_SETTINGS.MODEL_CONFIG.USE_DEFAULT', {
      model: modelLabel(feature, feature.default_model),
    }),
  },
  ...feature.models.map(model => ({
    value: model.id,
    label: model.coming_soon
      ? `${model.display_name} (${t('COSMOS_SETTINGS.MODEL_CONFIG.COMING_SOON')})`
      : model.display_name,
    disabled: model.coming_soon,
  })),
];

const applyPreferences = data => {
  apiKeyConfigured.value = data.api_key_configured;
  sendProductPhotos.value = data.catalog_send_product_photos;
  features.value = data.features;
  selectedModels.value = Object.fromEntries(
    data.features.map(feature => [feature.key, feature.selected_model || ''])
  );
};

const savePreferences = async (payload, successMessage) => {
  try {
    const { data } = await CosmosPreferencesAPI.update(payload);
    applyPreferences(data);
    useAlert(successMessage);
    return true;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('COSMOS_SETTINGS.API.ERROR'));
    return false;
  }
};

const saveApiKey = async () => {
  isSavingKey.value = true;
  const saved = await savePreferences(
    { api_key: apiKey.value },
    t('COSMOS_SETTINGS.API_KEY.SAVE_SUCCESS')
  );
  if (saved) apiKey.value = '';
  isSavingKey.value = false;
};

const removeApiKey = () =>
  savePreferences(
    { api_key: null },
    t('COSMOS_SETTINGS.API_KEY.REMOVE_SUCCESS')
  );

const saveModels = () =>
  savePreferences(
    { cosmos_models: selectedModels.value },
    t('COSMOS_SETTINGS.API.SUCCESS')
  );

const saveSendProductPhotos = async value => {
  const saved = await savePreferences(
    { catalog_send_product_photos: value },
    t('COSMOS_SETTINGS.API.SUCCESS')
  );
  // Put the switch back so it keeps matching the saved setting.
  if (!saved) sendProductPhotos.value = !value;
};

onMounted(async () => {
  try {
    const { data } = await CosmosPreferencesAPI.get();
    applyPreferences(data);
  } catch (error) {
    useAlert(t('COSMOS_SETTINGS.API.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
});
</script>

<template>
  <SettingsLayout
    :is-loading="isLoading"
    :loading-message="t('COSMOS_SETTINGS.LOADING')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="t('COSMOS_SETTINGS.TITLE')"
        :description="t('COSMOS_SETTINGS.DESCRIPTION')"
      />
    </template>
    <template #body>
      <SectionLayout
        :title="t('COSMOS_SETTINGS.API_KEY.TITLE')"
        :description="t('COSMOS_SETTINGS.API_KEY.DESCRIPTION')"
      >
        <div class="flex flex-col gap-3">
          <p class="text-body-main text-n-slate-11">
            {{
              apiKeyConfigured
                ? t('COSMOS_SETTINGS.API_KEY.CONFIGURED')
                : t('COSMOS_SETTINGS.API_KEY.NOT_CONFIGURED')
            }}
          </p>
          <div class="flex items-start gap-2">
            <Input
              v-model="apiKey"
              type="password"
              class="flex-1"
              autocomplete="off"
              :placeholder="
                apiKeyConfigured
                  ? t('COSMOS_SETTINGS.API_KEY.REPLACE_PLACEHOLDER')
                  : t('COSMOS_SETTINGS.API_KEY.PLACEHOLDER')
              "
              @enter="saveApiKey"
            />
            <Button
              :label="t('COSMOS_SETTINGS.API_KEY.SAVE')"
              :disabled="!apiKey"
              :is-loading="isSavingKey"
              @click="saveApiKey"
            />
            <Button
              v-if="apiKeyConfigured"
              :label="t('COSMOS_SETTINGS.API_KEY.REMOVE')"
              variant="faded"
              color="ruby"
              @click="removeApiKey"
            />
          </div>
        </div>
      </SectionLayout>

      <SectionLayout
        v-if="isCatalogEnabled"
        :title="t('COSMOS_SETTINGS.SALES.TITLE')"
        :description="t('COSMOS_SETTINGS.SALES.DESCRIPTION')"
        with-border
      >
        <div class="flex items-center justify-between gap-4 py-2">
          <div class="flex flex-col min-w-0">
            <span class="text-body-main text-n-slate-12">
              {{ t('COSMOS_SETTINGS.SALES.SEND_PRODUCT_PHOTOS') }}
            </span>
            <span class="text-label-small text-n-slate-11">
              {{ t('COSMOS_SETTINGS.SALES.SEND_PRODUCT_PHOTOS_HINT') }}
            </span>
          </div>
          <Switch
            v-model="sendProductPhotos"
            @update:model-value="saveSendProductPhotos"
          />
        </div>
      </SectionLayout>

      <SectionLayout
        :title="t('COSMOS_SETTINGS.MODEL_CONFIG.TITLE')"
        :description="t('COSMOS_SETTINGS.MODEL_CONFIG.DESCRIPTION')"
        with-border
      >
        <div class="flex flex-col gap-6">
          <div
            v-for="group in featureGroups"
            :key="group.key"
            class="flex flex-col gap-1"
          >
            <h5 class="text-heading-3 text-n-slate-12 mb-2">
              {{ group.title }}
            </h5>
            <div
              v-for="feature in group.features"
              :key="feature.key"
              class="flex items-center justify-between gap-4 py-2 border-b border-n-weak last:border-b-0"
            >
              <div class="flex flex-col min-w-0">
                <span class="text-body-main text-n-slate-12">
                  {{
                    t(`COSMOS_SETTINGS.MODEL_CONFIG.FEATURES.${feature.key}`)
                  }}
                </span>
                <span class="text-label-small text-n-slate-11">
                  {{ feature.key }}
                </span>
              </div>
              <Select
                v-model="selectedModels[feature.key]"
                :options="modelOptions(feature)"
                :aria-label="
                  t(`COSMOS_SETTINGS.MODEL_CONFIG.FEATURES.${feature.key}`)
                "
                @change="saveModels"
              />
            </div>
          </div>
        </div>
      </SectionLayout>
    </template>
  </SettingsLayout>
</template>
