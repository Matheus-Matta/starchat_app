<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { ORDER_STATUS_COLORS } from 'dashboard/routes/dashboard/catalog/constants';

const props = defineProps({
  status: { type: String, required: true },
  // The overall situation of the order, or its payment.
  payment: { type: Boolean, default: false },
});

const { t } = useI18n();

const label = computed(() =>
  props.payment
    ? t(`CATALOG.ORDERS.PAYMENT_STATUSES.${props.status}`)
    : t(`CATALOG.ORDERS.OVERALL_STATUSES.${props.status}`)
);
</script>

<template>
  <span
    class="inline-flex px-2 py-0.5 rounded-md text-label-small whitespace-nowrap"
    :class="ORDER_STATUS_COLORS[status]"
  >
    {{ label }}
  </span>
</template>
