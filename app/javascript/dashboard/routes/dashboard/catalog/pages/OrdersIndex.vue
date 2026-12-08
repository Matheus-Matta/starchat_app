<script setup>
import { ref, computed, watch, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import CatalogOrdersAPI from 'dashboard/api/catalog/orders';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogOrderStatusBadge from 'dashboard/components-next/Catalog/CatalogOrderStatusBadge.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';
import {
  ITEMS_PER_PAGE,
  ORDER_OVERALL_STATUSES,
  SEARCH_DEBOUNCE_MS,
} from '../constants';
import { formatCurrency, formatDateTime } from '../helpers';

const { t, locale } = useI18n();
const router = useRouter();

const orders = ref([]);
const statusCounts = ref({});
const totalCount = ref(0);
const currentPage = ref(1);
const search = ref('');
const status = ref('');
const isLoading = ref(true);

const headers = computed(() => [
  t('CATALOG.ORDERS.TABLE.NUMBER'),
  t('CATALOG.ORDERS.TABLE.CUSTOMER'),
  t('CATALOG.ORDERS.TABLE.DATE'),
  t('CATALOG.ORDERS.TABLE.TOTAL'),
  t('CATALOG.ORDERS.TABLE.PAYMENT'),
  t('CATALOG.ORDERS.TABLE.STATUS'),
]);

const allCount = computed(() =>
  Object.values(statusCounts.value).reduce((sum, count) => sum + count, 0)
);
const tabs = computed(() => [
  { value: '', label: t('CATALOG.ORDERS.ALL'), count: allCount.value },
  ...ORDER_OVERALL_STATUSES.filter(value => statusCounts.value[value]).map(
    value => ({
      value,
      label: t(`CATALOG.ORDERS.OVERALL_STATUSES.${value}`),
      count: statusCounts.value[value],
    })
  ),
]);

const fetchOrders = async () => {
  try {
    const { data } = await CatalogOrdersAPI.get({
      page: currentPage.value,
      q: search.value || undefined,
      status: status.value || undefined,
    });
    orders.value = data.payload;
    totalCount.value = data.meta.total_count;
    statusCounts.value = data.meta.status_counts;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const fromFirstPage = () => {
  currentPage.value = 1;
  fetchOrders();
};

const selectStatus = value => {
  status.value = value;
  fromFirstPage();
};

const openOrder = order =>
  router.push({
    name: 'catalog_order_show',
    params: { orderId: order.id },
  });

watch(search, useDebounceFn(fromFirstPage, SEARCH_DEBOUNCE_MS));
watch(currentPage, fetchOrders);
onMounted(fetchOrders);
</script>

<template>
  <CatalogPageLayout
    v-model:search="search"
    v-model:current-page="currentPage"
    :title="t('CATALOG.ORDERS.TITLE')"
    :description="t('CATALOG.ORDERS.DESCRIPTION')"
    show-search
    :search-placeholder="t('CATALOG.ORDERS.SEARCH')"
    :is-loading="isLoading"
    :total-items="totalCount"
    :items-per-page="ITEMS_PER_PAGE"
    :show-pagination="totalCount > ITEMS_PER_PAGE"
  >
    <div class="flex flex-wrap gap-2 mb-4">
      <button
        v-for="tab in tabs"
        :key="tab.value"
        type="button"
        class="flex items-center gap-1.5 px-3 py-1 border rounded-lg text-label-small"
        :class="
          status === tab.value
            ? 'border-n-brand bg-n-brand/10 text-n-blue-11'
            : 'border-n-weak text-n-slate-11 hover:bg-n-alpha-1'
        "
        @click="selectStatus(tab.value)"
      >
        {{ tab.label }}
        <span class="text-n-slate-10">{{ tab.count }}</span>
      </button>
    </div>

    <BaseTable
      :headers="headers"
      :items="orders"
      :no-data-message="t('CATALOG.ORDERS.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow
          v-for="order in items"
          :key="order.id"
          :item="order"
          class="cursor-pointer hover:bg-n-alpha-1"
          @click="openOrder(order)"
        >
          <BaseTableCell>
            <span class="text-n-slate-12">#{{ order.number }}</span>
          </BaseTableCell>
          <BaseTableCell>
            <div class="flex flex-col min-w-0">
              <router-link
                v-if="order.contact_id"
                :to="{
                  name: 'contacts_edit',
                  params: { contactId: order.contact_id },
                }"
                class="truncate text-n-blue-11 hover:underline"
                @click.stop
              >
                {{ order.customer_name }}
              </router-link>
              <span v-else class="truncate text-n-slate-12">
                {{ order.customer_name }}
              </span>
              <span
                v-if="order.customer_document"
                class="text-label-small text-n-slate-10"
              >
                {{ order.customer_document }}
              </span>
            </div>
          </BaseTableCell>
          <BaseTableCell>
            {{ formatDateTime(order.created_at, locale) }}
          </BaseTableCell>
          <BaseTableCell>
            <span class="text-n-slate-12">
              {{ formatCurrency(order.total, locale) }}
            </span>
          </BaseTableCell>
          <BaseTableCell>
            <CatalogOrderStatusBadge :status="order.payment_status" payment />
          </BaseTableCell>
          <BaseTableCell>
            <CatalogOrderStatusBadge :status="order.overall_status" />
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>
  </CatalogPageLayout>
</template>
