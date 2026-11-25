<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { dynamicTime } from 'shared/helpers/timeHelper';
import CatalogWhatsappInboxesAPI from 'dashboard/api/catalog/whatsappInboxes';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { SKU_PLACEHOLDER } from 'dashboard/routes/dashboard/catalog/constants';

// Asks before connecting a WhatsApp Cloud inbox to a Meta catalog, since turning it on
// creates the catalog at Meta and shows it to customers on the number.
const props = defineProps({
  // A WhatsApp Cloud inbox as the catalog whatsapp_inboxes endpoint returns it.
  inbox: { type: Object, required: true },
});

const { t } = useI18n();

const state = ref({ ...props.inbox });
const productUrl = ref(props.inbox.catalog_product_url || '');
const confirmDialog = ref(null);
const isSaving = ref(false);

watch(
  () => props.inbox,
  inbox => {
    state.value = { ...inbox };
    productUrl.value = inbox.catalog_product_url || '';
  }
);

const isEnabled = computed({
  get: () => Boolean(state.value.catalog_id),
  set: enabled => (enabled ? confirmDialog.value.open() : update({ enabled })),
});

const syncStatus = computed(() => {
  const sync = state.value.catalog_sync;
  if (!sync) return t('CATALOG.WHATSAPP.NEVER_SYNCED');
  const at = dynamicTime(new Date(sync.at).getTime() / 1000);
  if (sync.error)
    return t('CATALOG.WHATSAPP.SYNC_ERROR', { at, error: sync.error });
  return t('CATALOG.WHATSAPP.SYNC_DONE', {
    at,
    count: sync.synced,
    skipped: sync.skipped_without_image.length,
  });
});

const update = async (params, successMessage) => {
  isSaving.value = true;
  try {
    const { data } = await CatalogWhatsappInboxesAPI.update(
      state.value.id,
      params
    );
    state.value = data;
    useAlert(
      successMessage ||
        t(
          params.enabled
            ? 'CATALOG.WHATSAPP.ENABLED_SUCCESS'
            : 'CATALOG.WHATSAPP.DISABLED_SUCCESS'
        )
    );
    return true;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
    return false;
  } finally {
    isSaving.value = false;
  }
};

const enable = async () => {
  if (await update({ enabled: true })) confirmDialog.value.close();
};

const syncNow = async () => {
  try {
    await CatalogWhatsappInboxesAPI.sync(state.value.id);
    useAlert(t('CATALOG.WHATSAPP.SYNC_STARTED'));
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  }
};
</script>

<template>
  <SettingsToggleSection
    v-model="isEnabled"
    :header="t('CATALOG.WHATSAPP.ENABLE_TITLE')"
    :description="t('CATALOG.WHATSAPP.ENABLE_DESCRIPTION')"
  >
    <template v-if="isEnabled" #editor>
      <div class="flex flex-col gap-3">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <div class="flex flex-col">
            <span class="text-body-main text-n-slate-12">
              {{ t('CATALOG.WHATSAPP.CONNECTED', { id: state.catalog_id }) }}
            </span>
            <span
              class="text-label-small"
              :class="
                state.catalog_sync?.error ? 'text-n-ruby-11' : 'text-n-slate-11'
              "
            >
              {{ syncStatus }}
            </span>
          </div>
          <Button
            icon="i-lucide-refresh-cw"
            :label="t('CATALOG.WHATSAPP.SYNC')"
            variant="faded"
            size="sm"
            @click="syncNow"
          />
        </div>
        <div class="flex flex-wrap items-end gap-2">
          <Input
            v-model="productUrl"
            class="flex-1 min-w-64"
            :label="t('CATALOG.WHATSAPP.PRODUCT_URL')"
            :placeholder="
              t('CATALOG.WHATSAPP.PRODUCT_URL_PLACEHOLDER', {
                placeholder: SKU_PLACEHOLDER,
              })
            "
          />
          <Button
            :label="t('CATALOG.COMMON.SAVE')"
            size="sm"
            :is-loading="isSaving"
            @click="
              update(
                { catalog_product_url: productUrl },
                t('CATALOG.WHATSAPP.PRODUCT_URL_SAVED')
              )
            "
          />
        </div>
        <p class="!m-0 text-label-small text-n-slate-11">
          {{
            t('CATALOG.WHATSAPP.PRODUCT_URL_HINT', {
              placeholder: SKU_PLACEHOLDER,
            })
          }}
        </p>
      </div>
    </template>
    <Dialog
      ref="confirmDialog"
      :title="t('CATALOG.WHATSAPP.CONFIRM_TITLE')"
      :description="t('CATALOG.WHATSAPP.CONFIRM_DESCRIPTION')"
      :confirm-button-label="t('CATALOG.WHATSAPP.CONFIRM_BUTTON')"
      :is-loading="isSaving"
      @confirm="enable"
    />
  </SettingsToggleSection>
</template>
