<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useSalesBreakdowns } from 'dashboard/composables/useSalesBreakdowns';
import CatalogSalesReportAPI from 'dashboard/api/catalog/salesReport';
import ReportHeader from './components/ReportHeader.vue';
import SalesBreakdownTable from './components/SalesBreakdownTable.vue';

// One breakdown of the sales report whole, with the period and filters of the report.
const { t, locale } = useI18n();
const route = useRoute();
const { breakdownOf, asSales } = useSalesBreakdowns();

const breakdown = computed(() => breakdownOf(route.params.breakdown));
const rows = ref(null);
const { run, isPending: isLoading } = useAbortableRequest();

const date = unix =>
  new Date(unix * 1000).toLocaleDateString(locale.value.replace('_', '-'));
const period = computed(() =>
  t('SALES_REPORTS.PERIOD', {
    since: date(route.query.since),
    until: date(route.query.until),
  })
);

watch(
  () => [route.params.breakdown, route.query],
  async ([name, query]) => {
    rows.value = null;
    try {
      const result = await run(signal =>
        CatalogSalesReportAPI.breakdown(
          name,
          {
            ...query,
            timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          },
          { signal }
        )
      );
      if (result) rows.value = result.data.rows.map(asSales);
    } catch (error) {
      useAlert(t('SALES_REPORTS.ERROR'));
    }
  },
  { immediate: true }
);
</script>

<template>
  <ReportHeader
    has-back-button
    :header-title="breakdown.titleText"
    :header-description="period"
  />
  <div class="pb-8">
    <div
      v-if="isLoading"
      class="flex items-center justify-center gap-2 py-16 text-body-main text-n-slate-11"
    >
      <span class="text-lg i-lucide-loader-2 animate-spin" />
      {{ t('SALES_REPORTS.LOADING') }}
    </div>
    <SalesBreakdownTable
      v-else-if="rows"
      :rows="rows"
      :label-of="breakdown.labelOf"
      :columns="breakdown.columns"
    />
  </div>
</template>
