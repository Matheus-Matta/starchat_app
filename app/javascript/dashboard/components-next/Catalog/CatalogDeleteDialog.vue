<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

defineProps({
  name: { type: String, default: '' },
  isLoading: { type: Boolean, default: false },
});

const emit = defineEmits(['confirm']);
const { t } = useI18n();
const dialogRef = ref(null);

defineExpose({
  open: () => dialogRef.value?.open(),
  close: () => dialogRef.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="alert"
    :title="t('CATALOG.COMMON.DELETE_CONFIRM_TITLE', { name })"
    :description="t('CATALOG.COMMON.DELETE_CONFIRM_DESCRIPTION')"
    :confirm-button-label="t('CATALOG.COMMON.DELETE')"
    :is-loading="isLoading"
    @confirm="emit('confirm')"
  />
</template>
