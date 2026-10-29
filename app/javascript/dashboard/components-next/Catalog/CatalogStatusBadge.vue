<script setup>
import { useI18n } from 'vue-i18n';

defineProps({
  active: { type: Boolean, required: true },
});

const { t } = useI18n();
</script>

<template>
  <span
    class="inline-flex px-2 py-0.5 rounded-md text-label-small"
    :class="
      active ? 'bg-n-teal-3 text-n-teal-11' : 'bg-n-slate-3 text-n-slate-11'
    "
  >
    {{ active ? t('CATALOG.COMMON.ACTIVE') : t('CATALOG.COMMON.INACTIVE') }}
  </span>
</template>
