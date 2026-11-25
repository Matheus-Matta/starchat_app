<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogImportsAPI from 'dashboard/api/catalog/imports';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';
import { dynamicTime } from 'shared/helpers/timeHelper';
import { downloadBlobFile } from 'dashboard/helper/downloadHelper';
import { IMPORT_ACCEPTED_FILES, IMPORT_TEMPLATE_URL } from '../constants';

const { t } = useI18n();

const imports = ref([]);
const isLoading = ref(true);
const isUploading = ref(false);
const fileInputRef = ref(null);
const isExporting = ref(false);

const headers = computed(() => [
  t('CATALOG.IMPORTS.TABLE.DATE'),
  t('CATALOG.IMPORTS.TABLE.FILE'),
  t('CATALOG.IMPORTS.TABLE.STATUS'),
  t('CATALOG.IMPORTS.TABLE.RECORDS'),
  t('CATALOG.IMPORTS.TABLE.ERRORS'),
]);

const fetchImports = async () => {
  try {
    const { data } = await CatalogImportsAPI.get();
    imports.value = data.payload;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const uploadFile = async event => {
  const [file] = event.target.files || [];
  if (!file) return;
  isUploading.value = true;
  try {
    await CatalogImportsAPI.create(file);
    useAlert(t('CATALOG.IMPORTS.UPLOAD_SUCCESS'));
    await fetchImports();
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isUploading.value = false;
    event.target.value = '';
  }
};

const exportWorkbook = async () => {
  isExporting.value = true;
  try {
    const { data } = await CatalogImportsAPI.exportWorkbook();
    downloadBlobFile(
      `${t('CATALOG.IMPORTS.EXPORT_FILE_NAME')}-${new Date().toISOString().slice(0, 10)}.xlsx`,
      data
    );
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isExporting.value = false;
  }
};

const backfillDocuments = async () => {
  try {
    await CatalogImportsAPI.backfillDocuments();
    useAlert(t('CATALOG.IMPORTS.BACKFILL_STARTED'));
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  }
};

onMounted(fetchImports);
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.IMPORTS.TITLE')"
    :description="t('CATALOG.IMPORTS.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <a :href="IMPORT_TEMPLATE_URL" download>
        <Button
          icon="i-lucide-download"
          :label="t('CATALOG.IMPORTS.DOWNLOAD_TEMPLATE')"
          variant="faded"
          color="slate"
          size="sm"
        />
      </a>
      <Button
        v-tooltip.bottom="t('CATALOG.IMPORTS.BACKFILL_HINT')"
        icon="i-lucide-id-card"
        :label="t('CATALOG.IMPORTS.BACKFILL')"
        variant="faded"
        color="slate"
        size="sm"
        @click="backfillDocuments"
      />
      <Button
        icon="i-lucide-refresh-cw"
        :aria-label="t('CATALOG.IMPORTS.REFRESH')"
        variant="faded"
        color="slate"
        size="sm"
        @click="fetchImports"
      />
      <Button
        icon="i-lucide-file-spreadsheet"
        :label="t('CATALOG.IMPORTS.EXPORT')"
        variant="faded"
        size="sm"
        :is-loading="isExporting"
        @click="exportWorkbook"
      />
      <Button
        icon="i-lucide-upload"
        :label="t('CATALOG.IMPORTS.UPLOAD')"
        size="sm"
        :is-loading="isUploading"
        @click="fileInputRef.click()"
      />
      <input
        ref="fileInputRef"
        type="file"
        :accept="IMPORT_ACCEPTED_FILES"
        class="hidden"
        @change="uploadFile"
      />
    </template>
    <BaseTable
      :headers="headers"
      :items="imports"
      :no-data-message="t('CATALOG.IMPORTS.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow v-for="item in items" :key="item.id" :item="item">
          <BaseTableCell>
            {{ dynamicTime(new Date(item.created_at).getTime() / 1000) }}
          </BaseTableCell>
          <BaseTableCell>
            <span class="text-n-slate-12">{{ item.file_name }}</span>
          </BaseTableCell>
          <BaseTableCell>
            {{ t(`CATALOG.IMPORTS.STATUSES.${item.status}`) }}
          </BaseTableCell>
          <BaseTableCell>
            <template v-if="item.total_records !== null">
              {{
                t('CATALOG.IMPORTS.RECORDS', {
                  processed: item.processed_records,
                  total: item.total_records,
                })
              }}
            </template>
          </BaseTableCell>
          <BaseTableCell>
            <a
              v-if="item.failed_records_url"
              :href="item.failed_records_url"
              class="text-n-blue-11 hover:underline"
            >
              {{ t('CATALOG.IMPORTS.ERRORS_FILE') }}
            </a>
            <span v-else-if="item.processing_errors">
              {{ item.processing_errors }}
            </span>
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>
  </CatalogPageLayout>
</template>
