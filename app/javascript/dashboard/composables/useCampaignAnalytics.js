import { computed } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export function useCampaignAnalytics() {
  const { isFeatureFlagEnabled } = usePolicy();
  const canViewAnalytics = computed(() =>
    isFeatureFlagEnabled(FEATURE_FLAGS.CAMPAIGN_ANALYTICS)
  );

  return { canViewAnalytics, showPaywall: computed(() => false) };
}
