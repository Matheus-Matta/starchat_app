<script setup>
import { computed, ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useStore } from 'dashboard/composables/store';
import CosmosPreferencesAPI from 'dashboard/api/cosmos/preferences';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// How Cosmos sells from the catalog: selling turns on per assistant, the product
// photos and orders without online payment for the whole account, and the rest lives in the catalog.
const props = defineProps({
  assistant: {
    type: Object,
    default: () => ({}),
  },
});

const { t } = useI18n();
const route = useRoute();
const store = useStore();
const { isAdmin } = useAdmin();

const CATALOG_LINKS = [
  {
    name: 'catalog_payments_index',
    icon: 'i-lucide-credit-card',
    key: 'PAYMENTS',
  },
  { name: 'catalog_freight_index', icon: 'i-lucide-truck', key: 'FREIGHT' },
  { name: 'catalog_rules_index', icon: 'i-lucide-sparkles', key: 'RULES' },
  {
    name: 'catalog_coupons_index',
    icon: 'i-lucide-ticket-percent',
    key: 'COUPONS',
  },
];

// Account-wide sales options, saved in the Cosmos preferences.
const ACCOUNT_OPTIONS = [
  {
    key: 'catalog_send_product_photos',
    title: 'COSMOS_SETTINGS.SALES.SEND_PRODUCT_PHOTOS',
    description: 'COSMOS_SETTINGS.SALES.SEND_PRODUCT_PHOTOS_HINT',
  },
  {
    key: 'catalog_place_order_without_payment',
    title: 'COSMOS.ASSISTANTS.SALES.PLACE_ORDER_WITHOUT_PAYMENT.TITLE',
    description:
      'COSMOS.ASSISTANTS.SALES.PLACE_ORDER_WITHOUT_PAYMENT.DESCRIPTION',
  },
];

// What the customer gives before the order; the CPF or CNPJ is on unless turned off.
const REQUIRED_DETAILS = [
  { key: 'catalog_require_document', label: 'DOCUMENT' },
  { key: 'catalog_require_email', label: 'EMAIL' },
];
const SAVED_KEYS = [
  ...ACCOUNT_OPTIONS.map(({ key }) => key),
  ...REQUIRED_DETAILS.map(({ key }) => key),
];

const isSaving = ref(false);
const accountOptions = ref({});
const isSalesOn = computed(
  () => !!props.assistant?.config?.feature_catalog_sales
);

const toggleSales = async value => {
  isSaving.value = true;
  try {
    // The API merges this into the assistant config, keeping the other settings.
    await store.dispatch('cosmosAssistants/update', {
      id: props.assistant.id,
      assistant: { config: { feature_catalog_sales: value } },
    });
    useAlert(t('COSMOS.ASSISTANTS.SALES.SAVED'));
  } catch {
    useAlert(t('COSMOS.ASSISTANTS.SALES.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const pickAccountOptions = data =>
  Object.fromEntries(SAVED_KEYS.map(key => [key, data[key]]));

const toggleAccountOption = async (key, value) => {
  isSaving.value = true;
  accountOptions.value = { ...accountOptions.value, [key]: value };
  try {
    const { data } = await CosmosPreferencesAPI.update({ [key]: value });
    accountOptions.value = pickAccountOptions(data);
    useAlert(t('COSMOS.ASSISTANTS.SALES.SAVED'));
  } catch {
    // Put the switch back so it keeps matching the saved setting.
    accountOptions.value = { ...accountOptions.value, [key]: !value };
    useAlert(t('COSMOS.ASSISTANTS.SALES.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

// These settings belong to the account, which only admins may read and change.
onMounted(async () => {
  if (!isAdmin.value) return;
  const { data } = await CosmosPreferencesAPI.get();
  accountOptions.value = pickAccountOptions(data);
});
</script>

<template>
  <div class="flex flex-col gap-6">
    <div
      class="flex flex-col gap-4 p-4 rounded-xl border border-n-weak bg-n-alpha-1"
    >
      <div class="flex items-start justify-between gap-4">
        <div class="flex flex-col gap-0.5">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('COSMOS.ASSISTANTS.SALES.ENABLE.TITLE') }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{ t('COSMOS.ASSISTANTS.SALES.ENABLE.DESCRIPTION') }}
          </span>
        </div>
        <Switch
          :model-value="isSalesOn"
          :aria-label="t('COSMOS.ASSISTANTS.SALES.ENABLE.TITLE')"
          :class="{ 'pointer-events-none': isSaving }"
          @update:model-value="toggleSales"
        />
      </div>
      <template v-if="isAdmin">
        <div
          v-for="option in ACCOUNT_OPTIONS"
          :key="option.key"
          class="flex items-start justify-between gap-4"
          :class="{ 'opacity-50': !isSalesOn }"
        >
          <div class="flex flex-col gap-0.5">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t(option.title) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t(option.description) }}
            </span>
          </div>
          <Switch
            :model-value="!!accountOptions[option.key]"
            :aria-label="t(option.title)"
            :class="{ 'pointer-events-none': isSaving }"
            @update:model-value="
              value => toggleAccountOption(option.key, value)
            "
          />
        </div>
        <div
          class="flex flex-col gap-3 pt-4 border-t border-n-weak"
          :class="{ 'opacity-50': !isSalesOn }"
        >
          <div class="flex flex-col gap-0.5">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('COSMOS.ASSISTANTS.SALES.REQUIRED_DETAILS.TITLE') }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t('COSMOS.ASSISTANTS.SALES.REQUIRED_DETAILS.DESCRIPTION') }}
            </span>
          </div>
          <div
            v-for="detail in REQUIRED_DETAILS"
            :key="detail.key"
            class="flex items-start justify-between gap-4 ps-3"
          >
            <div class="flex flex-col gap-0.5">
              <span class="text-sm text-n-slate-12">
                {{
                  t(
                    `COSMOS.ASSISTANTS.SALES.REQUIRED_DETAILS.${detail.label}.TITLE`
                  )
                }}
              </span>
              <span class="text-xs text-n-slate-11">
                {{
                  t(
                    `COSMOS.ASSISTANTS.SALES.REQUIRED_DETAILS.${detail.label}.DESCRIPTION`
                  )
                }}
              </span>
            </div>
            <Switch
              :model-value="!!accountOptions[detail.key]"
              :aria-label="
                t(
                  `COSMOS.ASSISTANTS.SALES.REQUIRED_DETAILS.${detail.label}.TITLE`
                )
              "
              :class="{ 'pointer-events-none': isSaving }"
              @update:model-value="
                value => toggleAccountOption(detail.key, value)
              "
            />
          </div>
        </div>
      </template>
    </div>

    <div class="flex flex-col gap-2">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('COSMOS.ASSISTANTS.SALES.CATALOG.TITLE') }}
      </span>
      <span class="text-sm text-n-slate-11">
        {{ t('COSMOS.ASSISTANTS.SALES.CATALOG.DESCRIPTION') }}
      </span>
      <div class="grid grid-cols-1 gap-2 sm:grid-cols-2">
        <router-link
          v-for="link in CATALOG_LINKS"
          :key="link.name"
          :to="{
            name: link.name,
            params: { accountId: route.params.accountId },
          }"
          class="flex items-start gap-3 p-3 rounded-xl border border-n-weak hover:bg-n-alpha-1"
        >
          <Icon :icon="link.icon" class="size-4 mt-0.5 text-n-slate-11" />
          <div class="flex flex-col gap-0.5 min-w-0">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t(`COSMOS.ASSISTANTS.SALES.CATALOG.${link.key}.TITLE`) }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{ t(`COSMOS.ASSISTANTS.SALES.CATALOG.${link.key}.DESCRIPTION`) }}
            </span>
          </div>
        </router-link>
      </div>
    </div>
  </div>
</template>
