<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useRoute, useRouter } from 'vue-router';
import { subDays, format } from 'date-fns';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useMapGetter } from 'dashboard/composables/store';
import WootDatePicker from 'dashboard/components/ui/DatePicker/DatePicker.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import BarChart from 'shared/components/charts/BarChart.vue';
import { getUnixStartOfDay, getUnixEndOfDay } from 'helpers/DateHelper';
import { DATE_RANGE_TYPES } from 'dashboard/components/ui/DatePicker/helpers/DatePickerHelper';
import {
  downloadCsvFile,
  downloadXlsFile,
} from 'dashboard/helper/downloadHelper';
import CatalogSalesReportAPI from 'dashboard/api/catalog/salesReport';
import CatalogCategoriesAPI from 'dashboard/api/catalog/categories';
import {
  useSalesBreakdowns,
  SALES_BREAKDOWN_NAMES,
} from 'dashboard/composables/useSalesBreakdowns';
import { PAYMENT_METHODS } from 'dashboard/routes/dashboard/catalog/constants';
import ReportHeader from './components/ReportHeader.vue';
import DownloadReportButton from './components/DownloadReportButton.vue';
import SalesRankingCard from './components/SalesRankingCard.vue';

// Everything sold through the catalog: totals, average ticket and where the sales came from.
const CHART_HEIGHT = 256;
const SOURCES = ['agent', 'ai'];
const FILTER_KEYS = [
  'seller_id',
  'inbox_id',
  'team_id',
  'source',
  'payment_method',
  'category_id',
];

const { t, locale } = useI18n();
const store = useStore();
const agents = useMapGetter('agents/getAgents');
const inboxes = useMapGetter('inboxes/getInboxes');
const teams = useMapGetter('teams/getTeams');

const route = useRoute();
const router = useRouter();
const { breakdownOf, asSales, money, number } = useSalesBreakdowns();

// The period and filters live in the URL, so they are still there when coming back from
// the page of a breakdown.
const { query } = route;
const customDateRange = ref(
  query.since
    ? [new Date(query.since * 1000), new Date(query.until * 1000)]
    : [subDays(new Date(), 29), new Date()]
);
const selectedDateRange = ref(query.range || DATE_RANGE_TYPES.LAST_30_DAYS);
const filters = ref(
  Object.fromEntries(FILTER_KEYS.map(key => [key, query[key] || '']))
);
const categories = ref([]);
const report = ref(null);
const { run, isPending: isLoading } = useAbortableRequest();

const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;

// The first option names the filter, so a row of 'All' still says what each one is.
const withAll = (key, options) => [
  {
    value: '',
    label: t('SALES_REPORTS.FILTERS.ALL', {
      name: t(`SALES_REPORTS.FILTERS.${key.toUpperCase()}`),
    }),
  },
  ...options,
];

const filterOptions = computed(() => ({
  seller_id: withAll(
    'seller_id',
    agents.value.map(agent => ({ value: String(agent.id), label: agent.name }))
  ),
  inbox_id: withAll(
    'inbox_id',
    inboxes.value.map(inbox => ({ value: String(inbox.id), label: inbox.name }))
  ),
  team_id: withAll(
    'team_id',
    teams.value.map(team => ({ value: String(team.id), label: team.name }))
  ),
  source: withAll(
    'source',
    SOURCES.map(source => ({
      value: source,
      label: t(`SALES_REPORTS.SOURCES.${source}`),
    }))
  ),
  payment_method: withAll(
    'payment_method',
    PAYMENT_METHODS.map(({ value }) => ({
      value,
      label: t(`CATALOG.PAYMENT_METHODS.${value}`),
    }))
  ),
  category_id: withAll(
    'category_id',
    categories.value.map(category => ({
      value: String(category.id),
      label: category.path,
    }))
  ),
}));

const filterParams = () => ({
  since: getUnixStartOfDay(customDateRange.value[0]),
  until: getUnixEndOfDay(customDateRange.value[1]),
  ...Object.fromEntries(
    Object.entries(filters.value).filter(([, value]) => value !== '')
  ),
});
const params = () => ({ ...filterParams(), timezone });

const fetchReport = async () => {
  router.replace({
    query: { ...filterParams(), range: selectedDateRange.value },
  });
  try {
    const result = await run(signal =>
      CatalogSalesReportAPI.get(params(), { signal })
    );
    if (result) report.value = result.data;
  } catch (error) {
    report.value = null;
    useAlert(t('SALES_REPORTS.ERROR'));
  }
};

const onDateRangeChange = ([start, end, rangeType]) => {
  customDateRange.value = [start, end];
  selectedDateRange.value = rangeType || DATE_RANGE_TYPES.CUSTOM_RANGE;
  fetchReport();
};

const setFilter = (key, value) => {
  filters.value[key] = value;
  fetchReport();
};

const download = async fileType => {
  try {
    const { data } = await CatalogSalesReportAPI.export(params());
    const fileName = `sales-report-${params().since}`;
    if (fileType === 'xls') downloadXlsFile(`${fileName}.xlsx`, data);
    else downloadCsvFile(`${fileName}.csv`, data);
  } catch (error) {
    useAlert(t('SALES_REPORTS.ERROR'));
  }
};

const summary = computed(() => report.value?.summary);

// Eight cards, each with an optional line under the value.
const metrics = computed(() => {
  const { summary: totals, cancelled, carts } = report.value;
  return [
    {
      key: 'REVENUE',
      value: money(totals.revenue),
      detail: t('SALES_REPORTS.METRICS.REVENUE_DETAIL', {
        discount: money(totals.discount),
        freight: money(totals.freight),
      }),
    },
    { key: 'ORDERS', value: number(totals.orders) },
    { key: 'AVERAGE_TICKET', value: money(totals.average_ticket) },
    {
      key: 'UNITS',
      value: number(totals.units),
      detail: t('SALES_REPORTS.METRICS.UNITS_DETAIL', {
        value: number(totals.units_per_order),
      }),
    },
    {
      key: 'CUSTOMERS',
      value: number(totals.customers),
      detail: t('SALES_REPORTS.METRICS.CUSTOMERS_DETAIL', {
        value: money(totals.revenue_per_customer),
      }),
    },
    {
      key: 'PAID',
      value: money(totals.paid),
      detail: t('SALES_REPORTS.METRICS.PAID_DETAIL', {
        value: money(totals.balance_due),
      }),
    },
    {
      key: 'CANCELLED',
      value: number(cancelled.orders),
      detail: money(cancelled.revenue),
    },
    {
      key: 'CONVERSION',
      value: `${number(carts.conversion)}%`,
      detail: t('SALES_REPORTS.METRICS.CONVERSION_DETAIL', {
        ordered: carts.ordered,
        total: carts.total,
      }),
    },
  ];
});

// The axis has a narrow fixed margin, so its ticks (called without a datum) get compact
// numbers; the tooltips keep the full value.
const compactNumber = computed(
  () =>
    new Intl.NumberFormat(locale.value.replace('_', '-'), {
      notation: 'compact',
      maximumFractionDigits: 1,
    })
);
const chartMoney = (value, datum) =>
  datum === undefined ? compactNumber.value.format(value) : money(value);

// Every day of the period, with the days without sales at zero.
const days = computed(() => {
  const revenues = Object.fromEntries(
    report.value.by_day.map(day => [day.date, Number(day.revenue)])
  );
  const list = [];
  const day = new Date(customDateRange.value[0]);
  day.setHours(0, 0, 0, 0);
  while (day <= customDateRange.value[1]) {
    const key = format(day, 'yyyy-MM-dd');
    list.push({ date: new Date(day), revenue: revenues[key] || 0 });
    day.setDate(day.getDate() + 1);
  }
  return list;
});

const dayChart = computed(() => ({
  categories: days.value.map(day =>
    day.date.toLocaleDateString(locale.value.replace('_', '-'), {
      day: '2-digit',
      month: '2-digit',
    })
  ),
  series: [
    {
      id: 'revenue',
      label: t('SALES_REPORTS.CHARTS.REVENUE'),
      color: 'rgb(var(--blue-9))',
      data: days.value.map(day => ({ value: day.revenue })),
    },
  ],
}));

const hourChart = computed(() => ({
  categories: report.value.by_hour.map(row => String(row.hour)),
  series: [
    {
      id: 'orders',
      label: t('SALES_REPORTS.CHARTS.ORDERS'),
      color: 'rgb(var(--teal-9))',
      data: report.value.by_hour.map(row => ({ value: row.orders })),
    },
  ],
}));

const revenueOf = row => money(row.revenue);

// In pairs, so the cards side by side talk about related things.
const breakdowns = computed(() =>
  SALES_BREAKDOWN_NAMES.map(name => ({
    ...breakdownOf(name),
    rows: report.value[name].map(asSales),
    to: {
      name: 'sales_report_breakdown',
      params: { breakdown: name },
      query: filterParams(),
    },
  }))
);

onMounted(async () => {
  store.dispatch('agents/get');
  store.dispatch('inboxes/get');
  store.dispatch('teams/get');
  fetchReport();
  const { data } = await CatalogCategoriesAPI.get();
  categories.value = data.payload;
});
</script>

<template>
  <ReportHeader
    :header-title="t('SALES_REPORTS.HEADER')"
    :header-description="t('SALES_REPORTS.DESCRIPTION')"
  >
    <DownloadReportButton
      :label="t('SALES_REPORTS.DOWNLOAD')"
      @download="download"
    />
  </ReportHeader>

  <div class="flex flex-col gap-4 pb-8">
    <div class="flex flex-col gap-3">
      <WootDatePicker
        v-model:date-range="customDateRange"
        v-model:range-type="selectedDateRange"
        @date-range-changed="onDateRangeChange"
      />
      <div class="grid grid-cols-2 gap-3 lg:grid-cols-3 2xl:grid-cols-6">
        <ComboBox
          v-for="key in FILTER_KEYS"
          :key="key"
          :model-value="filters[key]"
          :options="filterOptions[key]"
          :placeholder="t(`SALES_REPORTS.FILTERS.${key.toUpperCase()}`)"
          class="!w-full [&>div>button]:h-8"
          @update:model-value="value => setFilter(key, value)"
        />
      </div>
    </div>

    <div
      v-if="!report && isLoading"
      class="flex items-center justify-center gap-2 py-16 text-body-main text-n-slate-11"
    >
      <span class="text-lg i-lucide-loader-2 animate-spin" />
      {{ t('SALES_REPORTS.LOADING') }}
    </div>

    <div
      v-else-if="report"
      class="flex flex-col gap-4 transition-opacity"
      :class="{ 'opacity-60': isLoading }"
    >
      <div class="grid grid-cols-2 gap-4 lg:grid-cols-4">
        <div
          v-for="metric in metrics"
          :key="metric.key"
          class="flex flex-col gap-1 p-4 min-w-0 outline-1 outline outline-n-container rounded-xl bg-n-solid-2"
        >
          <span class="truncate text-label-small text-n-slate-11">
            {{ t(`SALES_REPORTS.METRICS.${metric.key}`) }}
          </span>
          <span class="truncate text-heading-1 text-n-slate-12 tabular-nums">
            {{ metric.value }}
          </span>
          <span
            class="min-h-5 truncate text-label-small text-n-slate-10"
            :title="metric.detail"
          >
            {{ metric.detail }}
          </span>
        </div>
      </div>

      <div class="grid gap-4 lg:grid-cols-2">
        <section
          class="flex flex-col gap-3 p-5 min-w-0 outline-1 outline outline-n-container rounded-xl bg-n-solid-2"
        >
          <span class="text-heading-3 text-n-slate-12">
            {{ t('SALES_REPORTS.CHARTS.BY_DAY') }}
          </span>
          <BarChart
            v-if="summary.orders"
            :data="dayChart"
            :aria-label="t('SALES_REPORTS.CHARTS.BY_DAY')"
            :format-value="chartMoney"
            :height="CHART_HEIGHT"
            timeseries
          />
          <p v-else class="!m-0 text-body-main text-n-slate-11">
            {{ t('SALES_REPORTS.NO_DATA') }}
          </p>
        </section>
        <section
          class="flex flex-col gap-3 p-5 min-w-0 outline-1 outline outline-n-container rounded-xl bg-n-solid-2"
        >
          <span class="text-heading-3 text-n-slate-12">
            {{ t('SALES_REPORTS.CHARTS.BY_HOUR') }}
          </span>
          <BarChart
            v-if="summary.orders"
            :data="hourChart"
            :aria-label="t('SALES_REPORTS.CHARTS.BY_HOUR')"
            :y-step-size="1"
            :height="CHART_HEIGHT"
            timeseries
          />
          <p v-else class="!m-0 text-body-main text-n-slate-11">
            {{ t('SALES_REPORTS.NO_DATA') }}
          </p>
        </section>
      </div>

      <div class="grid gap-4 lg:grid-cols-2">
        <SalesRankingCard
          v-for="breakdown in breakdowns"
          :key="breakdown.name"
          :title="breakdown.titleText"
          :rows="breakdown.rows"
          :label-of="breakdown.labelOf"
          :value-of="revenueOf"
          :detail-of="breakdown.detailOf"
          :to="breakdown.to"
        />
      </div>
    </div>
  </div>
</template>
