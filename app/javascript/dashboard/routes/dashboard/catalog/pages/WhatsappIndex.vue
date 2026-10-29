<script setup>
import { ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { dynamicTime } from 'shared/helpers/timeHelper';
import CatalogWhatsappInboxesAPI from 'dashboard/api/catalog/whatsappInboxes';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { SKU_PLACEHOLDER } from '../constants';

const { t } = useI18n();

const inboxes = ref([]);
const settings = ref({});
const isLoading = ref(true);

const fetchInboxes = async () => {
  try {
    const { data } = await CatalogWhatsappInboxesAPI.get();
    inboxes.value = data.payload;
    settings.value = Object.fromEntries(
      data.payload.map(inbox => [
        inbox.id,
        {
          catalogId: inbox.catalog_id || '',
          productUrl: inbox.catalog_product_url || '',
        },
      ])
    );
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const saveCatalogId = async inbox => {
  try {
    await CatalogWhatsappInboxesAPI.update(inbox.id, settings.value[inbox.id]);
    useAlert(t('CATALOG.WHATSAPP.SAVE_SUCCESS'));
    await fetchInboxes();
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  }
};

const syncInbox = async inbox => {
  try {
    await CatalogWhatsappInboxesAPI.sync(inbox.id);
    useAlert(t('CATALOG.WHATSAPP.SYNC_STARTED'));
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  }
};

const syncStatus = sync => {
  if (!sync) return t('CATALOG.WHATSAPP.NEVER_SYNCED');
  const at = dynamicTime(new Date(sync.at).getTime() / 1000);
  if (sync.error)
    return t('CATALOG.WHATSAPP.SYNC_ERROR', { at, error: sync.error });
  return t('CATALOG.WHATSAPP.SYNC_DONE', {
    at,
    count: sync.synced,
    skipped: sync.skipped_without_image.length,
  });
};

onMounted(fetchInboxes);
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.WHATSAPP.TITLE')"
    :description="t('CATALOG.WHATSAPP.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        icon="i-lucide-refresh-cw"
        :label="t('CATALOG.IMPORTS.REFRESH')"
        variant="faded"
        color="slate"
        size="sm"
        @click="fetchInboxes"
      />
    </template>
    <p v-if="!inboxes.length" class="py-20 text-center text-n-slate-11">
      {{ t('CATALOG.WHATSAPP.EMPTY') }}
    </p>
    <div class="flex flex-col gap-4">
      <section
        v-for="inbox in inboxes"
        :key="inbox.id"
        class="flex flex-col gap-3 p-4 border rounded-lg border-n-weak"
      >
        <div class="flex flex-col">
          <span class="text-heading-3 text-n-slate-12">{{ inbox.name }}</span>
          <span class="text-label-small text-n-slate-10">
            {{ inbox.phone_number }}
          </span>
        </div>
        <div class="flex flex-wrap items-end gap-2">
          <Input
            v-model="settings[inbox.id].catalogId"
            class="flex-1 min-w-48"
            :label="t('CATALOG.WHATSAPP.CATALOG_ID')"
            :placeholder="t('CATALOG.WHATSAPP.CATALOG_ID_PLACEHOLDER')"
          />
          <Input
            v-model="settings[inbox.id].productUrl"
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
            @click="saveCatalogId(inbox)"
          />
          <Button
            v-if="inbox.catalog_id"
            icon="i-lucide-refresh-cw"
            :label="t('CATALOG.WHATSAPP.SYNC')"
            variant="faded"
            size="sm"
            @click="syncInbox(inbox)"
          />
        </div>
        <p class="text-label-small text-n-slate-11">
          {{
            t('CATALOG.WHATSAPP.PRODUCT_URL_HINT', {
              placeholder: SKU_PLACEHOLDER,
            })
          }}
        </p>
        <p
          v-if="inbox.catalog_id"
          class="text-label-small"
          :class="
            inbox.catalog_sync?.error ? 'text-n-ruby-11' : 'text-n-slate-11'
          "
        >
          {{ syncStatus(inbox.catalog_sync) }}
        </p>
      </section>
    </div>
  </CatalogPageLayout>
</template>
