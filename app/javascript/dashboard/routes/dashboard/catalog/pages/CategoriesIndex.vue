<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogCategoriesAPI from 'dashboard/api/catalog/categories';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import CatalogStatusBadge from 'dashboard/components-next/Catalog/CatalogStatusBadge.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';

const { t } = useI18n();

const emptyForm = () => ({
  id: null,
  name: '',
  parent_id: '',
  position: 0,
  active: true,
});

const categories = ref([]);
const isLoading = ref(true);
const isSaving = ref(false);
const form = ref(emptyForm());
const selectedCategory = ref(null);
const formDialogRef = ref(null);
const deleteDialogRef = ref(null);

const headers = computed(() => [
  t('CATALOG.CATEGORIES.TABLE.NAME'),
  t('CATALOG.CATEGORIES.TABLE.PRODUCTS'),
  t('CATALOG.CATEGORIES.TABLE.STATUS'),
  '',
]);
const parentOptions = computed(() => [
  { value: '', label: t('CATALOG.CATEGORIES.FORM.NO_PARENT') },
  ...categories.value
    .filter(category => category.id !== form.value.id)
    .map(category => ({ value: category.id, label: category.path })),
]);
// Listed by path so subcategories sit under their parents.
const sortedCategories = computed(() =>
  [...categories.value].sort((a, b) => a.path.localeCompare(b.path))
);

const fetchCategories = async () => {
  try {
    const { data } = await CatalogCategoriesAPI.get();
    categories.value = data.payload;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const openForm = category => {
  form.value = category
    ? { ...category, parent_id: category.parent_id || '' }
    : emptyForm();
  formDialogRef.value.open();
};

const saveCategory = async () => {
  isSaving.value = true;
  const payload = {
    category: {
      name: form.value.name,
      parent_id: form.value.parent_id || null,
      position: form.value.position,
      active: form.value.active,
    },
  };
  try {
    if (form.value.id) {
      await CatalogCategoriesAPI.update(form.value.id, payload);
    } else {
      await CatalogCategoriesAPI.create(payload);
    }
    useAlert(t('CATALOG.COMMON.SAVE_SUCCESS'));
    formDialogRef.value.close();
    await fetchCategories();
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const confirmDelete = category => {
  selectedCategory.value = category;
  deleteDialogRef.value.open();
};

const deleteCategory = async () => {
  try {
    await CatalogCategoriesAPI.delete(selectedCategory.value.id);
    useAlert(t('CATALOG.COMMON.DELETE_SUCCESS'));
    await fetchCategories();
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    deleteDialogRef.value.close();
  }
};

onMounted(fetchCategories);
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.CATEGORIES.TITLE')"
    :description="t('CATALOG.CATEGORIES.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        icon="i-lucide-plus"
        :label="t('CATALOG.CATEGORIES.NEW')"
        size="sm"
        @click="openForm(null)"
      />
    </template>
    <BaseTable
      :headers="headers"
      :items="sortedCategories"
      :no-data-message="t('CATALOG.CATEGORIES.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow
          v-for="category in items"
          :key="category.id"
          :item="category"
        >
          <BaseTableCell>
            <span class="text-n-slate-12">{{ category.path }}</span>
          </BaseTableCell>
          <BaseTableCell>{{ category.products_count }}</BaseTableCell>
          <BaseTableCell>
            <CatalogStatusBadge :active="category.active" />
          </BaseTableCell>
          <BaseTableCell align="end">
            <div class="flex justify-end gap-1">
              <Button
                icon="i-lucide-pencil"
                variant="ghost"
                color="slate"
                size="sm"
                :aria-label="t('CATALOG.COMMON.EDIT')"
                @click="openForm(category)"
              />
              <Button
                icon="i-lucide-trash-2"
                variant="ghost"
                color="ruby"
                size="sm"
                :aria-label="t('CATALOG.COMMON.DELETE')"
                @click="confirmDelete(category)"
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
          ? t('CATALOG.CATEGORIES.FORM.EDIT_TITLE')
          : t('CATALOG.CATEGORIES.FORM.CREATE_TITLE')
      "
      :confirm-button-label="t('CATALOG.COMMON.SAVE')"
      :is-loading="isSaving"
      :disable-confirm-button="!form.name"
      @confirm="saveCategory"
    >
      <div class="flex flex-col gap-4">
        <Input v-model="form.name" :label="t('CATALOG.CATEGORIES.FORM.NAME')" />
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.CATEGORIES.FORM.PARENT') }}
          <Select v-model="form.parent_id" :options="parentOptions" />
        </label>
        <Input
          v-model="form.position"
          type="number"
          :label="t('CATALOG.CATEGORIES.FORM.POSITION')"
        />
        <label class="flex items-center gap-2 text-body-main text-n-slate-12">
          <Switch v-model="form.active" />
          {{ t('CATALOG.CATEGORIES.FORM.ACTIVE') }}
        </label>
      </div>
    </Dialog>

    <CatalogDeleteDialog
      ref="deleteDialogRef"
      :name="selectedCategory?.name"
      @confirm="deleteCategory"
    />
  </CatalogPageLayout>
</template>
