<script setup>
import EmptyState from 'dashboard/components/widgets/EmptyState.vue';
import { onMounted } from 'vue';
import { getSupportWidget } from 'dashboard/helper/supportWidget';
import NextButton from 'dashboard/components-next/button/Button.vue';

const toggleSupportWidgetVisibility = () => {
  getSupportWidget()?.toggleBubbleVisibility('show');
};

const toggleSupportWidget = () => {
  if (window.$starchats) {
    window.$starchats.toggle();
  }
};

const setupListenerForWidgetEvent = () => {
  window.addEventListener('starchats:on-message', () => {
    toggleSupportWidgetVisibility();
  });
};

onMounted(() => {
  toggleSupportWidgetVisibility();
  setupListenerForWidgetEvent();
});
</script>

<template>
  <div class="items-center bg-n-slate-2 flex justify-center h-full w-full">
    <EmptyState
      class="max-w-lg"
      :title="$t('APP_GLOBAL.ACCOUNT_SUSPENDED.TITLE')"
      :message="$t('APP_GLOBAL.ACCOUNT_SUSPENDED.MESSAGE')"
    >
      <div class="flex flex-col items-center gap-3 mt-4">
        <NextButton
          icon="i-lucide-life-buoy"
          :label="$t('SIDEBAR_ITEMS.CONTACT_SUPPORT')"
          @click="toggleSupportWidget"
        />
      </div>
    </EmptyState>
  </div>
</template>
