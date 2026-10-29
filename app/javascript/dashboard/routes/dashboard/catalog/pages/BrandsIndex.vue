<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogBrandsAPI from 'dashboard/api/catalog/brands';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import CatalogStatusBadge from 'dashboard/components-next/Catalog/CatalogStatusBadge.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';

const { t } = useI18n();

const emptyForm = () => ({ id: null, name: '', active: true });

const brands = ref([]);
const isLoading = ref(true);
const isSaving = ref(false);
const form = ref(emptyForm());
const selectedBrand = ref(null);
const formDialogRef = ref(null);
const deleteDialogRef = ref(null);

const headers = computed(() => [
  t('CATALOG.BRANDS.TABLE.NAME'),
  t('CATALOG.BRANDS.TABLE.STATUS'),
  '',
]);

const fetchBrands = async () => {
  try {
    const { data } = await CatalogBrandsAPI.get();
    brands.value = data.payload;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const openForm = brand => {
  form.value = brand ? { ...brand } : emptyForm();
  formDialogRef.value.open();
};

const saveBrand = async () => {
  isSaving.value = true;
  const payload = {
    brand: { name: form.value.name, active: form.value.active },
  };
  try {
    if (form.value.id) {
      await CatalogBrandsAPI.update(form.value.id, payload);
    } else {
      await CatalogBrandsAPI.create(payload);
    }
    useAlert(t('CATALOG.COMMON.SAVE_SUCCESS'));
    formDialogRef.value.close();
    await fetchBrands();
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const confirmDelete = brand => {
  selectedBrand.value = brand;
  deleteDialogRef.value.open();
};

const deleteBrand = async () => {
  try {
    await CatalogBrandsAPI.delete(selectedBrand.value.id);
    useAlert(t('CATALOG.COMMON.DELETE_SUCCESS'));
    await fetchBrands();
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    deleteDialogRef.value.close();
  }
};

onMounted(fetchBrands);
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.BRANDS.TITLE')"
    :description="t('CATALOG.BRANDS.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        icon="i-lucide-plus"
        :label="t('CATALOG.BRANDS.NEW')"
        size="sm"
        @click="openForm(null)"
      />
    </template>
    <BaseTable
      :headers="headers"
      :items="brands"
      :no-data-message="t('CATALOG.BRANDS.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow v-for="brand in items" :key="brand.id" :item="brand">
          <BaseTableCell>
            <span class="text-n-slate-12">{{ brand.name }}</span>
          </BaseTableCell>
          <BaseTableCell>
            <CatalogStatusBadge :active="brand.active" />
          </BaseTableCell>
          <BaseTableCell align="end">
            <div class="flex justify-end gap-1">
              <Button
                icon="i-lucide-pencil"
                variant="ghost"
                color="slate"
                size="sm"
                :aria-label="t('CATALOG.COMMON.EDIT')"
                @click="openForm(brand)"
              />
              <Button
                icon="i-lucide-trash-2"
                variant="ghost"
                color="ruby"
                size="sm"
                :aria-label="t('CATALOG.COMMON.DELETE')"
                @click="confirmDelete(brand)"
              />
            </div>
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>

    <Dialog
      ref="formDialogRef"
      :title="
        form.id
          ? t('CATALOG.BRANDS.FORM.EDIT_TITLE')
          : t('CATALOG.BRANDS.FORM.CREATE_TITLE')
      "
      :confirm-button-label="t('CATALOG.COMMON.SAVE')"
      :is-loading="isSaving"
      :disable-confirm-button="!form.name"
      @confirm="saveBrand"
    >
      <div class="flex flex-col gap-4">
        <Input v-model="form.name" :label="t('CATALOG.BRANDS.FORM.NAME')" />
        <label class="flex items-center gap-2 text-body-main text-n-slate-12">
          <Switch v-model="form.active" />
          {{ t('CATALOG.BRANDS.FORM.ACTIVE') }}
        </label>
      </div>
    </Dialog>

    <CatalogDeleteDialog
      ref="deleteDialogRef"
      :name="selectedBrand?.name"
      @confirm="deleteBrand"
    />
  </CatalogPageLayout>
</template>
