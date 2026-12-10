<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CatalogRulesAPI from 'dashboard/api/catalog/rules';
import CatalogCategoriesAPI from 'dashboard/api/catalog/categories';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import CatalogStatusBadge from 'dashboard/components-next/Catalog/CatalogStatusBadge.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';
import RuleDialog from '../components/RuleDialog.vue';
import { formatPrice } from '../helpers';

const { t } = useI18n();

const rules = ref([]);
const categories = ref([]);
const isLoading = ref(true);
const selectedRule = ref(null);
const ruleDialogRef = ref(null);
const deleteDialogRef = ref(null);

const headers = computed(() => [
  t('CATALOG.RULES.TABLE.KIND'),
  t('CATALOG.RULES.TABLE.OFFERED'),
  t('CATALOG.RULES.TABLE.APPLIES_TO'),
  t('CATALOG.RULES.TABLE.PRICE'),
  t('CATALOG.RULES.TABLE.POSITION'),
  t('CATALOG.RULES.TABLE.STATUS'),
  '',
]);

const appliesTo = rule => {
  if (rule.scope === 'product') {
    return t('CATALOG.RULES.APPLIES.PRODUCTS', {
      names: rule.products.map(product => product.name).join(', '),
    });
  }
  const parts = [
    rule.categories.length
      ? t('CATALOG.RULES.APPLIES.CATEGORIES', {
          names: rule.categories.map(category => category.name).join(', '),
        })
      : t('CATALOG.RULES.APPLIES.ANY_CATEGORY'),
  ];
  if (rule.price_min !== null) {
    parts.push(
      t('CATALOG.RULES.APPLIES.PRICE_FROM', {
        value: formatPrice(rule.price_min),
      })
    );
  }
  if (rule.price_max !== null) {
    parts.push(
      t('CATALOG.RULES.APPLIES.PRICE_UP_TO', {
        value: formatPrice(rule.price_max),
      })
    );
  }
  return parts.join(' · ');
};

const fetchRules = async () => {
  try {
    const { data } = await CatalogRulesAPI.get();
    rules.value = data.payload;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const confirmDelete = rule => {
  selectedRule.value = rule;
  deleteDialogRef.value.open();
};

const deleteRule = async () => {
  try {
    await CatalogRulesAPI.delete(selectedRule.value.id);
    useAlert(t('CATALOG.COMMON.DELETE_SUCCESS'));
    await fetchRules();
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    deleteDialogRef.value.close();
  }
};

onMounted(async () => {
  const { data } = await CatalogCategoriesAPI.get();
  categories.value = data.payload;
  await fetchRules();
});
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.RULES.TITLE')"
    :description="t('CATALOG.RULES.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        icon="i-lucide-plus"
        :label="t('CATALOG.RULES.NEW')"
        size="sm"
        @click="ruleDialogRef.open(null)"
      />
    </template>
    <BaseTable
      :headers="headers"
      :items="rules"
      :no-data-message="t('CATALOG.RULES.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow v-for="rule in items" :key="rule.id" :item="rule">
          <BaseTableCell>
            <div class="flex items-center gap-2">
              {{ t(`CATALOG.RULE_KINDS.${rule.kind}`) }}
              <span
                v-if="rule.automatic"
                class="px-1.5 rounded-full text-label-small bg-n-blue-3 text-n-blue-11"
              >
                {{ t('CATALOG.RULES.AUTOMATIC') }}
              </span>
            </div>
          </BaseTableCell>
          <BaseTableCell>
            <span class="text-n-slate-12">{{
              rule.suggested_product.name
            }}</span>
          </BaseTableCell>
          <BaseTableCell>{{ appliesTo(rule) }}</BaseTableCell>
          <BaseTableCell>
            {{
              rule.price === null
                ? t('CATALOG.RULES.OWN_PRICE')
                : formatPrice(rule.price)
            }}
          </BaseTableCell>
          <BaseTableCell>{{ rule.position }}</BaseTableCell>
          <BaseTableCell>
            <CatalogStatusBadge :active="rule.active" />
          </BaseTableCell>
          <BaseTableCell align="end">
            <div class="flex justify-end gap-1">
              <Button
                icon="i-lucide-pencil"
                variant="ghost"
                color="slate"
                size="sm"
                :aria-label="t('CATALOG.COMMON.EDIT')"
                @click="ruleDialogRef.open(rule)"
              />
              <Button
                icon="i-lucide-trash-2"
                variant="ghost"
                color="ruby"
                size="sm"
                :aria-label="t('CATALOG.COMMON.DELETE')"
                @click="confirmDelete(rule)"
              />
            </div>
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>

    <template #dialogs>
      <RuleDialog
        ref="ruleDialogRef"
        :categories="categories"
        @saved="fetchRules"
      />
      <CatalogDeleteDialog
        ref="deleteDialogRef"
        :name="selectedRule?.suggested_product.name"
        @confirm="deleteRule"
      />
    </template>
  </CatalogPageLayout>
</template>
