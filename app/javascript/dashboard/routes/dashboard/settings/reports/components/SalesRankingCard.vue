<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// One breakdown of the sales report as a ranking: each row with its value and a bar
// relative to the first one.
const props = defineProps({
  title: { type: String, required: true },
  rows: { type: Array, required: true },
  labelOf: { type: Function, required: true },
  valueOf: { type: Function, required: true },
  detailOf: { type: Function, required: true },
  // The page with every row of this breakdown.
  to: { type: Object, required: true },
});

const ROW_LIMIT = 5;

const { t } = useI18n();

const visibleRows = computed(() => props.rows.slice(0, ROW_LIMIT));
const largest = computed(() =>
  Math.max(...visibleRows.value.map(row => Number(row.revenue)), 0)
);
const barWidth = row =>
  `${largest.value ? (Number(row.revenue) * 100) / largest.value : 0}%`;
</script>

<template>
  <section
    class="flex flex-col gap-4 p-5 outline-1 outline outline-n-container rounded-xl bg-n-solid-2"
  >
    <div class="flex items-center justify-between gap-3">
      <span class="truncate text-heading-3 text-n-slate-12">{{ title }}</span>
      <router-link
        v-if="rows.length"
        :to="to"
        class="flex items-center gap-1 text-label-small text-n-blue-11 hover:underline shrink-0"
      >
        {{ t('SALES_REPORTS.VIEW_ALL') }}
        <span class="i-lucide-arrow-right size-3.5" />
      </router-link>
    </div>
    <p v-if="!visibleRows.length" class="!m-0 text-body-main text-n-slate-11">
      {{ t('SALES_REPORTS.NO_DATA') }}
    </p>
    <ul v-else class="flex flex-col gap-4 !m-0 list-none">
      <li
        v-for="row in visibleRows"
        :key="row.key ?? row.sku"
        class="flex flex-col gap-1.5"
      >
        <div class="flex items-baseline justify-between gap-3">
          <span
            class="truncate text-body-main text-n-slate-12"
            :title="labelOf(row)"
          >
            {{ labelOf(row) }}
          </span>
          <span
            class="text-heading-3 text-n-slate-12 tabular-nums whitespace-nowrap"
          >
            {{ valueOf(row) }}
          </span>
        </div>
        <div class="h-1.5 rounded-full bg-n-alpha-2">
          <div
            class="h-full rounded-full bg-n-blue-9"
            :style="{ width: barWidth(row) }"
          />
        </div>
        <span class="text-label-small text-n-slate-11 tabular-nums">
          {{ detailOf(row) }}
        </span>
      </li>
    </ul>
  </section>
</template>
