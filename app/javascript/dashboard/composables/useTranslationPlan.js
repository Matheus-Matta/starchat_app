import { computed } from 'vue';

// Translation is available on every Starchats install; no plan gates it.
export function useTranslationPlan() {
  return {
    isAvailable: computed(() => true),
    needsUpgrade: computed(() => false),
  };
}
