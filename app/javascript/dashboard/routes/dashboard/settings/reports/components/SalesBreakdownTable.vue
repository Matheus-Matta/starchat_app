<script setup>
import { useI18n } from 'vue-i18n';
import { useSalesBreakdowns } from 'dashboard/composables/useSalesBreakdowns';

// Every row of one breakdown of the sales report.
const props = defineProps({
  rows: { type: Array, required: true },
  labelOf: { type: Function, required: true },
  // { units, ticket, share, countLabel }: the columns besides orders and revenue.
  columns: { type: Object, required: true },
});

const { t } = useI18n();
const { money, number } = useSalesBreakdowns();

const shareWidth = row => `${Math.min(Number(row.share), 100)}%`;
</script>

<template>
  <section
    class="overflow-hidden outline-1 outline outline-n-container rounded-xl bg-n-solid-2"
  >
    <p
      v-if="!props.rows.length"
      class="p-5 !m-0 text-body-main text-n-slate-11"
    >
      {{ t('SALES_REPORTS.NO_DATA') }}
    </p>
    <div v-else class="overflow-x-auto">
      <table class="w-full">
        <thead class="border-b border-n-container">
          <tr class="text-label-small text-n-slate-11">
            <th class="w-12 py-3 font-medium ps-5 text-start">#</th>
            <th class="px-3 py-3 font-medium text-start">
              {{ t('SALES_REPORTS.TABLE.NAME') }}
            </th>
            <th class="px-3 py-3 font-medium text-end">
              {{ t(columns.countLabel || 'SALES_REPORTS.TABLE.ORDERS') }}
            </th>
            <th v-if="columns.units" class="px-3 py-3 font-medium text-end">
              {{ t('SALES_REPORTS.TABLE.UNITS') }}
            </th>
            <th class="px-3 py-3 font-medium text-end">
              {{ t('SALES_REPORTS.TABLE.REVENUE') }}
            </th>
            <th v-if="columns.ticket" class="px-3 py-3 font-medium text-end">
              {{ t('SALES_REPORTS.TABLE.AVERAGE_TICKET') }}
            </th>
            <th v-if="columns.share" class="w-40 py-3 font-medium pe-5 text-end">
              {{ t('SALES_REPORTS.TABLE.SHARE') }}
            </th>
          </tr>
        </thead>
        <tbody class="divide-y divide-n-container">
          <tr
            v-for="(row, index) in props.rows"
            :key="row.key ?? row.sku"
            class="text-body-main text-n-slate-12"
          >
            <td class="py-3 ps-5 text-n-slate-11 tabular-nums">
              {{ index + 1 }}
            </td>
            <td class="px-3 py-3 truncate max-w-80" :title="labelOf(row)">
              {{ labelOf(row) }}
            </td>
            <td class="px-3 py-3 text-end tabular-nums">
              {{ number(row.orders) }}
            </td>
            <td v-if="columns.units" class="px-3 py-3 text-end tabular-nums">
              {{ number(row.units) }}
            </td>
            <td class="px-3 py-3 text-end tabular-nums whitespace-nowrap">
              {{ money(row.revenue) }}
            </td>
            <td
              v-if="columns.ticket"
              class="px-3 py-3 text-end tabular-nums whitespace-nowrap"
            >
              {{ money(row.average_ticket) }}
            </td>
            <td v-if="columns.share" class="py-3 pe-5">
              <div class="flex items-center justify-end gap-2">
                <div class="w-16 h-1.5 rounded-full bg-n-alpha-2 shrink-0">
                  <div
                    class="h-full rounded-full bg-n-blue-9"
                    :style="{ width: shareWidth(row) }"
                  />
                </div>
                <span class="w-12 text-end tabular-nums text-n-slate-11">
                  {{ number(row.share) }}%
                </span>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
