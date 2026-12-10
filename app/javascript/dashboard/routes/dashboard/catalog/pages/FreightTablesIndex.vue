<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogFreightTablesAPI from 'dashboard/api/catalog/freightTables';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import CatalogStatusBadge from 'dashboard/components-next/Catalog/CatalogStatusBadge.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';
import FreightTableDialog from '../components/FreightTableDialog.vue';
import { formatPrice, formatZip } from '../helpers';

const { t, locale } = useI18n();

const tables = ref([]);
const isLoading = ref(true);
const selectedTable = ref(null);
const tableDialogRef = ref(null);
const deleteDialogRef = ref(null);
const quoteZip = ref('');
const quotes = ref(null);
const isQuoting = ref(false);

const headers = computed(() => [
  t('CATALOG.FREIGHT.TABLE.NAME'),
  t('CATALOG.FREIGHT.TABLE.KIND'),
  t('CATALOG.FREIGHT.TABLE.CHARGES'),
  t('CATALOG.FREIGHT.TABLE.LEAD_DAYS'),
  t('CATALOG.FREIGHT.TABLE.STATUS'),
  '',
]);

const charges = table => {
  if (table.kind === 'zip_range') {
    return t('CATALOG.FREIGHT.CHARGES.RANGES', {
      count: table.zip_ranges.length,
    });
  }
  return [
    t('CATALOG.FREIGHT.CHARGES.FROM', { zip: formatZip(table.origin_zip) }),
    t('CATALOG.FREIGHT.CHARGES.PER_KM', {
      price: formatPrice(table.price_per_km),
    }),
    Number(table.fixed_fee)
      ? t('CATALOG.FREIGHT.CHARGES.FIXED', {
          price: formatPrice(table.fixed_fee),
        })
      : null,
    Number(table.min_value)
      ? t('CATALOG.FREIGHT.CHARGES.MIN', {
          price: formatPrice(table.min_value),
        })
      : null,
    table.reserve_value
      ? t('CATALOG.FREIGHT.CHARGES.RESERVE', {
          price: formatPrice(table.reserve_value),
        })
      : null,
    table.max_distance_km
      ? t('CATALOG.FREIGHT.CHARGES.MAX', {
          km: Number(table.max_distance_km).toLocaleString(
            locale.value.replace('_', '-')
          ),
        })
      : null,
  ]
    .filter(Boolean)
    .join(' · ');
};

const fetchTables = async () => {
  try {
    const { data } = await CatalogFreightTablesAPI.get();
    tables.value = data.payload;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const quote = async () => {
  isQuoting.value = true;
  try {
    const { data } = await CatalogFreightTablesAPI.quote(quoteZip.value);
    quotes.value = data.payload;
  } catch (error) {
    quotes.value = null;
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isQuoting.value = false;
  }
};

const confirmDelete = table => {
  selectedTable.value = table;
  deleteDialogRef.value.open();
};

const deleteTable = async () => {
  try {
    await CatalogFreightTablesAPI.delete(selectedTable.value.id);
    useAlert(t('CATALOG.COMMON.DELETE_SUCCESS'));
    await fetchTables();
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    deleteDialogRef.value.close();
  }
};

onMounted(fetchTables);
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.FREIGHT.TITLE')"
    :description="t('CATALOG.FREIGHT.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        icon="i-lucide-plus"
        :label="t('CATALOG.FREIGHT.NEW')"
        size="sm"
        @click="tableDialogRef.open(null)"
      />
    </template>

    <section
      class="flex flex-col gap-3 p-4 mb-6 border rounded-xl border-n-weak"
    >
      <span class="text-heading-3 text-n-slate-12">
        {{ t('CATALOG.FREIGHT.QUOTE.TITLE') }}
      </span>
      <form class="flex items-end gap-2" @submit.prevent="quote">
        <Input
          v-model="quoteZip"
          class="w-48"
          :label="t('CATALOG.FREIGHT.QUOTE.ZIP')"
          placeholder="01001-000"
        />
        <Button
          type="submit"
          icon="i-lucide-truck"
          :label="t('CATALOG.FREIGHT.QUOTE.SUBMIT')"
          size="sm"
          :is-loading="isQuoting"
          :disabled="!quoteZip"
        />
      </form>
      <p
        v-if="quotes && !quotes.length"
        class="!m-0 text-body-main text-n-slate-11"
      >
        {{ t('CATALOG.FREIGHT.QUOTE.NO_TABLES') }}
      </p>
      <ul v-else-if="quotes" class="flex flex-col gap-2 !m-0 list-none">
        <li
          v-for="result in quotes"
          :key="result.table_id"
          class="flex items-center justify-between gap-3 px-3 py-2 rounded-lg bg-n-alpha-1"
        >
          <div class="flex flex-col min-w-0">
            <span class="text-body-main text-n-slate-12">
              {{ result.table_name }}
            </span>
            <span
              class="text-label-small"
              :class="result.error ? 'text-n-ruby-11' : 'text-n-slate-11'"
            >
              {{ result.error || result.detail }}
            </span>
          </div>
          <div v-if="!result.error" class="flex flex-col items-end shrink-0">
            <span class="text-heading-3 text-n-slate-12">
              {{ formatPrice(result.value) }}
            </span>
            <span class="text-label-small text-n-slate-11">
              {{
                t('CATALOG.FREIGHT.QUOTE.LEAD_DAYS', {
                  count: result.lead_days,
                })
              }}
            </span>
          </div>
        </li>
      </ul>
    </section>

    <BaseTable
      :headers="headers"
      :items="tables"
      :no-data-message="t('CATALOG.FREIGHT.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow v-for="table in items" :key="table.id" :item="table">
          <BaseTableCell>
            <span class="text-n-slate-12">{{ table.name }}</span>
          </BaseTableCell>
          <BaseTableCell>
            {{ t(`CATALOG.FREIGHT.KINDS.${table.kind}`) }}
          </BaseTableCell>
          <BaseTableCell>{{ charges(table) }}</BaseTableCell>
          <BaseTableCell>
            {{
              t('CATALOG.FREIGHT.QUOTE.LEAD_DAYS', { count: table.lead_days })
            }}
          </BaseTableCell>
          <BaseTableCell>
            <CatalogStatusBadge :active="table.active" />
          </BaseTableCell>
          <BaseTableCell align="end">
            <div class="flex justify-end gap-1">
              <Button
                icon="i-lucide-pencil"
                variant="ghost"
                color="slate"
                size="sm"
                :aria-label="t('CATALOG.COMMON.EDIT')"
                @click="tableDialogRef.open(table)"
              />
              <Button
                icon="i-lucide-trash-2"
                variant="ghost"
                color="ruby"
                size="sm"
                :aria-label="t('CATALOG.COMMON.DELETE')"
                @click="confirmDelete(table)"
              />
            </div>
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>

    <template #dialogs>
      <FreightTableDialog ref="tableDialogRef" @saved="fetchTables" />
      <CatalogDeleteDialog
        ref="deleteDialogRef"
        :name="selectedTable?.name"
        @confirm="deleteTable"
      />
    </template>
  </CatalogPageLayout>
</template>
