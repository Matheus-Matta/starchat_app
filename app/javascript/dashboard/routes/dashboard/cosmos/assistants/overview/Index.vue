<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { usePolicy } from 'dashboard/composables/usePolicy';
import CosmosAssistant from 'dashboard/api/cosmos/assistant';
import {
  isAbortError,
  useAbortableRequest,
} from 'dashboard/composables/useAbortableRequest';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';

import PageLayout from 'dashboard/components-next/cosmos/PageLayout.vue';
import OverviewV2 from 'dashboard/components-next/cosmos/pageComponents/overview/v2/OverviewV2.vue';
import RangeSelector from 'dashboard/components-next/cosmos/pageComponents/overview/RangeSelector.vue';
import WelcomeCard from 'dashboard/components-next/cosmos/pageComponents/overview/WelcomeCard.vue';
import MetricCard from 'dashboard/components-next/cosmos/pageComponents/overview/MetricCard.vue';
import AssistantDrilldownDrawer from 'dashboard/components-next/cosmos/pageComponents/overview/AssistantDrilldownDrawer.vue';
import KnowledgeCard from 'dashboard/components-next/cosmos/pageComponents/overview/KnowledgeCard.vue';
import QuickLinks from 'dashboard/components-next/cosmos/pageComponents/overview/QuickLinks.vue';
import InboxBanner from 'dashboard/components-next/cosmos/pageComponents/overview/InboxBanner.vue';
import CoverageBanner from 'dashboard/components-next/cosmos/pageComponents/overview/CoverageBanner.vue';

const { t } = useI18n();
const route = useRoute();
const isOverviewV2Enabled =
  LocalStorage.get(LOCAL_STORAGE_KEYS.COSMOS_OVERVIEW_V2) === true;
// Drilldown is admin-only; the backend policy enforces the same restriction.
const { checkPermissions } = usePolicy();
const canDrilldown = computed(() => checkPermissions(['administrator']));

const selectedRange = ref('7');

const assistantId = computed(() => route.params.assistantId);
const metricStats = ref(null);
const faqStats = ref(null);

const { run: runMetricsRequest, isPending: isFetchingMetrics } =
  useAbortableRequest();
const { run: runFaqStatsRequest } = useAbortableRequest();

const fetchMetrics = async () => {
  metricStats.value = null;

  const requestMetrics = signal =>
    CosmosAssistant.getMetrics({
      assistantId: assistantId.value,
      range: selectedRange.value,
      signal,
    }).then(({ data }) => data);

  try {
    const data = await runMetricsRequest(async signal => {
      try {
        return await requestMetrics(signal);
      } catch (error) {
        if (isAbortError(error)) throw error;
        // One silent retry before giving up.
        return requestMetrics(signal);
      }
    });
    if (data) metricStats.value = data;
  } catch {
    metricStats.value = null;
  }
};

const fetchFaqStats = async () => {
  faqStats.value = null;

  try {
    const response = await runFaqStatsRequest(signal =>
      CosmosAssistant.getFaqStats({ assistantId: assistantId.value, signal })
    );
    if (response) faqStats.value = response.data;
  } catch {
    faqStats.value = null;
  }
};

const summaryStats = computed(() => {
  if (!metricStats.value || !faqStats.value) return null;

  return { ...metricStats.value, knowledge: faqStats.value };
});

if (!isOverviewV2Enabled) {
  watch([selectedRange, assistantId], fetchMetrics, { immediate: true });
  watch(assistantId, fetchFaqStats, { immediate: true });
}

// `direction` says whether a rising trend is good ('up'), bad ('down'), or
// neutral, so we can colour the delta independently of its sign.
const resolveTrendGood = (trendValue, direction) => {
  if (direction === 'neutral' || trendValue === 0) return null;
  return direction === 'up' ? trendValue > 0 : trendValue < 0;
};

// Hours-saved is reported in hours, but large values read better as days.
const HOURS_PER_DAY = 24;
const DURATION_DAY_THRESHOLD_HOURS = 100;
const formatDuration = hours =>
  hours >= DURATION_DAY_THRESHOLD_HOURS
    ? t('COSMOS.OVERVIEW.V2.UNITS.DAYS', {
        value: Math.round(hours / HOURS_PER_DAY),
      })
    : t('COSMOS.OVERVIEW.V2.UNITS.HOURS', { value: hours });

// Trend units mirror the backend pack mode: a relative percent change for
// :percent metrics, a percentage-point delta for rate metrics packed as
// :point, and a plain number for :absolute counts like conversation depth.
const TREND_FORMATTERS = {
  percent: value => `${value}%`,
  point: value => t('COSMOS.OVERVIEW.UNITS.POINTS', { value }),
  absolute: value => `${value}`,
};

const metricFor = (statKey, formatValue, direction, trendKind = 'percent') => {
  const data = metricStats.value?.[statKey];
  if (!data) return { value: '—', trend: '', trendGood: null };

  const sign = data.trend > 0 ? '+' : '';
  return {
    value: formatValue(data.current),
    trend: `${sign}${TREND_FORMATTERS[trendKind](data.trend)}`,
    trendGood: resolveTrendGood(data.trend, direction),
  };
};

const metrics = computed(() => [
  {
    key: 'handled',
    metric: 'conversations_handled',
    label: t('COSMOS.OVERVIEW.METRICS.HANDLED.LABEL'),
    hint: t('COSMOS.OVERVIEW.METRICS.HANDLED.HINT'),
    ...metricFor('conversations_handled', v => v.toLocaleString(), 'up'),
  },
  {
    key: 'autoResolution',
    metric: 'auto_resolution_rate',
    label: t('COSMOS.OVERVIEW.METRICS.AUTO_RESOLUTION.LABEL'),
    hint: t('COSMOS.OVERVIEW.METRICS.AUTO_RESOLUTION.HINT'),
    ...metricFor('auto_resolution_rate', v => `${v}%`, 'up', 'point'),
  },
  {
    key: 'handoff',
    metric: 'handoff_rate',
    label: t('COSMOS.OVERVIEW.METRICS.HANDOFF.LABEL'),
    hint: t('COSMOS.OVERVIEW.METRICS.HANDOFF.HINT'),
    ...metricFor('handoff_rate', v => `${v}%`, 'down', 'point'),
  },
  {
    key: 'reopen',
    metric: 'reopen_rate',
    label: t('COSMOS.OVERVIEW.METRICS.REOPEN.LABEL'),
    hint: t('COSMOS.OVERVIEW.METRICS.REOPEN.HINT'),
    ...metricFor('reopen_rate', v => `${v}%`, 'down', 'point'),
  },
  {
    key: 'hoursSaved',
    label: t('COSMOS.OVERVIEW.METRICS.HOURS_SAVED.LABEL'),
    hint: t('COSMOS.OVERVIEW.METRICS.HOURS_SAVED.HINT'),
    ...metricFor('hours_saved', formatDuration, 'up'),
  },
  {
    key: 'depth',
    label: t('COSMOS.OVERVIEW.METRICS.DEPTH.LABEL'),
    hint: t('COSMOS.OVERVIEW.METRICS.DEPTH.HINT'),
    ...metricFor(
      'conversation_depth',
      v => v.toFixed(1),
      'neutral',
      'absolute'
    ),
  },
]);

const drilldown = ref({ metric: '', label: '', value: '' });
const isDrilldownOpen = ref(false);

const openDrilldown = metric => {
  drilldown.value = {
    metric: metric.metric,
    label: metric.label,
    value: metric.value,
  };
  isDrilldownOpen.value = true;
};

const closeDrilldown = () => {
  isDrilldownOpen.value = false;
};
</script>

<template>
  <OverviewV2 v-if="isOverviewV2Enabled" />
  <PageLayout
    v-else
    :header-title="$t('COSMOS.OVERVIEW.HEADER')"
    :is-empty="false"
    :show-pagination-footer="false"
    :show-know-more="false"
    :feature-flag="FEATURE_FLAGS.COSMOS"
  >
    <template #headerActions>
      <RangeSelector v-model="selectedRange" />
    </template>
    <template #body>
      <div class="flex flex-col gap-6 pb-8">
        <InboxBanner />

        <CoverageBanner :knowledge="faqStats ?? undefined" />

        <WelcomeCard :range="selectedRange" :stats="summaryStats" />

        <div
          class="grid grid-cols-1 gap-px overflow-hidden border rounded-xl sm:grid-cols-2 lg:grid-cols-3 bg-n-weak border-n-weak"
        >
          <MetricCard
            v-for="metric in metrics"
            :key="metric.key"
            :label="metric.label"
            :value="metric.value"
            :trend="metric.trend"
            :hint="metric.hint"
            :trend-good="metric.trendGood"
            :loading="isFetchingMetrics"
            :clickable="
              canDrilldown && Boolean(metric.metric) && !isFetchingMetrics
            "
            @click="openDrilldown(metric)"
          />
        </div>

        <KnowledgeCard :knowledge="faqStats ?? undefined" />

        <QuickLinks />
      </div>

      <AssistantDrilldownDrawer
        v-if="canDrilldown"
        :open="isDrilldownOpen"
        :assistant-id="assistantId"
        :metric="drilldown.metric"
        :metric-name="drilldown.label"
        :metric-value="drilldown.value"
        :range="selectedRange"
        @close="closeDrilldown"
      />
    </template>
  </PageLayout>
</template>
