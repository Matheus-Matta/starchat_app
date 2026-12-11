<script setup>
import { ref, computed, watch, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import CatalogOrdersAPI from 'dashboard/api/catalog/orders';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogOrderStatusBadge from 'dashboard/components-next/Catalog/CatalogOrderStatusBadge.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import OrderItemsTable from '../components/OrderItemsTable.vue';
import {
  ITEMS_PER_PAGE,
  ORDER_OVERALL_STATUSES,
  ORDER_SOURCE_ICONS,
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
const expandedIds = ref([]);

const headers = computed(() => [
  { key: 'number', label: t('CATALOG.ORDERS.TABLE.NUMBER') },
  { key: 'date', label: t('CATALOG.ORDERS.TABLE.DATE') },
  { key: 'customer', label: t('CATALOG.ORDERS.TABLE.CUSTOMER') },
  { key: 'total', label: t('CATALOG.ORDERS.TABLE.TOTAL'), end: true },
  { key: 'payment', label: t('CATALOG.ORDERS.TABLE.PAYMENT') },
  { key: 'items', label: t('CATALOG.ORDERS.TABLE.ITEMS') },
  { key: 'status', label: t('CATALOG.ORDERS.TABLE.STATUS') },
  { key: 'actions', label: t('CATALOG.ORDERS.TABLE.ACTIONS'), end: true },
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

// Kit components are part of their kit: the count is of what the customer picked.
const itemCount = order =>
  order.items.filter(item => !item.parent_item_id).length;
const isExpanded = order => expandedIds.value.includes(order.id);
const toggleItems = order => {
  expandedIds.value = isExpanded(order)
    ? expandedIds.value.filter(id => id !== order.id)
    : [...expandedIds.value, order.id];
};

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
    expandedIds.value = [];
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
    v-model:current-page="currentPage"
    :title="t('CATALOG.ORDERS.TITLE')"
    :description="t('CATALOG.ORDERS.DESCRIPTION')"
    :is-loading="isLoading"
    :total-items="totalCount"
    :items-per-page="ITEMS_PER_PAGE"
    :show-pagination="totalCount > ITEMS_PER_PAGE"
  >
    <section
      class="overflow-hidden border rounded-lg shadow-sm border-n-weak bg-n-solid-1"
    >
      <header
        class="flex flex-wrap items-center justify-between gap-3 px-4 py-2.5 border-b border-n-weak"
      >
        <nav class="flex flex-wrap items-center gap-1">
          <button
            v-for="tab in tabs"
            :key="tab.value"
            type="button"
            class="flex items-center gap-1.5 px-2.5 py-1 rounded-md text-label"
            :class="
              status === tab.value
                ? 'bg-n-alpha-2 text-n-slate-12'
                : 'text-n-slate-11 hover:bg-n-alpha-1'
            "
            @click="selectStatus(tab.value)"
          >
            {{ tab.label }}
            <span
              class="px-1.5 rounded-md text-label-small"
              :class="
                status === tab.value
                  ? 'bg-n-brand/10 text-n-blue-11'
                  : 'bg-n-alpha-2 text-n-slate-11'
              "
            >
              {{ tab.count }}
            </span>
          </button>
        </nav>
        <div class="relative flex items-center">
          <Icon
            icon="i-lucide-search"
            class="absolute size-4 text-n-slate-10 start-2.5"
          />
          <Input
            v-model="search"
            type="search"
            :placeholder="t('CATALOG.ORDERS.SEARCH')"
            :custom-input-class="['h-8 !ps-8 !py-1 w-64']"
          />
        </div>
      </header>

      <div class="overflow-x-auto">
        <table v-if="orders.length" class="w-full min-w-[56rem]">
          <thead>
            <tr>
              <th
                v-for="header in headers"
                :key="header.key"
                class="px-4 py-2.5 font-normal border-b text-label-small text-n-slate-11 bg-n-alpha-1 border-n-weak whitespace-nowrap"
                :class="header.end ? 'text-end' : 'text-start'"
              >
                {{ header.label }}
              </th>
            </tr>
          </thead>
          <tbody>
            <template v-for="order in orders" :key="order.id">
              <tr
                class="cursor-pointer hover:bg-n-alpha-1"
                :class="{ 'bg-n-alpha-1': isExpanded(order) }"
                @click="openOrder(order)"
              >
                <td class="px-4 py-3 border-b border-n-weak">
                  <span
                    class="flex items-center gap-1.5 text-label text-n-slate-12 whitespace-nowrap"
                  >
                    #{{ order.number }}
                    <Icon
                      v-tooltip.top="
                        t(`CATALOG.ORDERS.SOURCES.${order.source}`)
                      "
                      :icon="ORDER_SOURCE_ICONS[order.source]"
                      class="size-3.5 text-n-slate-10"
                    />
                  </span>
                </td>
                <td
                  class="px-4 py-3 border-b border-n-weak text-body-main text-n-slate-11 whitespace-nowrap"
                >
                  {{ formatDateTime(order.created_at, locale) }}
                </td>
                <td class="px-4 py-3 border-b border-n-weak">
                  <div class="flex items-center gap-2.5 min-w-0 max-w-60">
                    <Avatar
                      :name="order.customer_name"
                      :size="32"
                      rounded-full
                    />
                    <div class="flex flex-col min-w-0">
                      <router-link
                        v-if="order.contact_id"
                        :to="{
                          name: 'contacts_edit',
                          params: { contactId: order.contact_id },
                        }"
                        class="truncate text-label text-n-slate-12 hover:underline"
                        @click.stop
                      >
                        {{ order.customer_name }}
                      </router-link>
                      <span v-else class="truncate text-label text-n-slate-12">
                        {{ order.customer_name }}
                      </span>
                      <span class="truncate text-label-small text-n-slate-10">
                        {{
                          order.customer_document ||
                          t('CATALOG.ORDERS.NO_DOCUMENT')
                        }}
                      </span>
                    </div>
                  </div>
                </td>
                <td
                  class="px-4 py-3 border-b border-n-weak text-label text-n-slate-12 text-end whitespace-nowrap"
                >
                  {{ formatCurrency(order.total, locale) }}
                </td>
                <td class="px-4 py-3 border-b border-n-weak">
                  <CatalogOrderStatusBadge
                    :status="order.payment_status"
                    payment
                  />
                </td>
                <td
                  class="px-4 py-3 border-b border-n-weak text-body-main text-n-slate-11 whitespace-nowrap"
                >
                  {{
                    t(
                      'CATALOG.ORDERS.ITEMS_COUNT',
                      { count: itemCount(order) },
                      itemCount(order)
                    )
                  }}
                </td>
                <td class="px-4 py-3 border-b border-n-weak">
                  <CatalogOrderStatusBadge :status="order.overall_status" />
                </td>
                <td class="px-4 py-3 border-b border-n-weak" @click.stop>
                  <div class="flex items-center justify-end gap-1.5">
                    <Button
                      v-tooltip.top="
                        isExpanded(order)
                          ? t('CATALOG.ORDERS.HIDE_ITEMS')
                          : t('CATALOG.ORDERS.SHOW_ITEMS')
                      "
                      :icon="
                        isExpanded(order) ? 'i-lucide-minus' : 'i-lucide-plus'
                      "
                      variant="outline"
                      color="slate"
                      size="xs"
                      :aria-expanded="isExpanded(order)"
                      :aria-label="
                        isExpanded(order)
                          ? t('CATALOG.ORDERS.HIDE_ITEMS')
                          : t('CATALOG.ORDERS.SHOW_ITEMS')
                      "
                      @click="toggleItems(order)"
                    />
                    <Button
                      v-tooltip.top="t('CATALOG.ORDERS.VIEW')"
                      icon="i-lucide-pencil"
                      variant="outline"
                      color="slate"
                      size="xs"
                      :aria-label="t('CATALOG.ORDERS.VIEW')"
                      @click="openOrder(order)"
                    />
                  </div>
                </td>
              </tr>
              <tr v-if="isExpanded(order)">
                <td
                  :colspan="headers.length"
                  class="px-4 pt-1 pb-4 border-b border-n-weak bg-n-alpha-1"
                >
                  <div
                    class="overflow-hidden border rounded-lg border-n-weak bg-n-solid-1"
                  >
                    <OrderItemsTable :items="order.items" />
                  </div>
                </td>
              </tr>
            </template>
          </tbody>
        </table>
        <div
          v-else
          class="flex flex-col items-center gap-2 px-4 py-16 text-center"
        >
          <Icon icon="i-lucide-archive" class="size-8 text-n-slate-9" />
          <span class="text-body-main text-n-slate-11">
            {{ t('CATALOG.ORDERS.EMPTY') }}
          </span>
        </div>
      </div>
    </section>
  </CatalogPageLayout>
</template>
