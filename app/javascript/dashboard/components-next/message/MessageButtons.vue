<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useMessageContext } from './provider.js';

// The buttons a message carries to the customer (reply buttons, a product card's Add button,
// a list and its rows, a link button, a WhatsApp template's buttons), shown under its text
// so the agent sees what the customer got. They are a picture only: nothing to tap here.
const { contentAttributes, additionalAttributes, inboxId } =
  useMessageContext();
const { t } = useI18n();
const getWhatsAppTemplates = useMapGetter('inboxes/getWhatsAppTemplates');

const TEMPLATE_BUTTON_ICONS = {
  URL: 'i-lucide-external-link',
  PHONE_NUMBER: 'i-lucide-phone',
  COPY_CODE: 'i-lucide-copy',
};
const REPLY_ICON = 'i-lucide-reply';

const templateButtons = computed(() => {
  const { name, language } = additionalAttributes.value?.templateParams || {};
  if (!name) return [];

  const templates = getWhatsAppTemplates.value(inboxId.value) || [];
  const template =
    templates.find(item => item.name === name && item.language === language) ||
    templates.find(item => item.name === name);
  const component = template?.components?.find(item => item.type === 'BUTTONS');
  return (component?.buttons || []).map(button => ({
    title: button.text,
    icon: TEMPLATE_BUTTON_ICONS[button.type] || REPLY_ICON,
  }));
});

const buttons = computed(() => {
  const attributes = contentAttributes.value || {};
  const addButton = attributes.catalogAdd?.button;
  const replies = (attributes.items || [])
    .filter(item => item.title)
    .map(item => ({ title: item.title, icon: REPLY_ICON }));

  return [
    ...(addButton ? [{ title: addButton, icon: 'i-lucide-plus' }] : []),
    ...replies,
    ...templateButtons.value,
  ];
});

const list = computed(() => contentAttributes.value?.catalogList);
const link = computed(() => contentAttributes.value?.ctaUrl);
const hasButtons = computed(
  () => buttons.value.length > 0 || !!list.value || !!link.value?.url
);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div
    v-if="hasButtons"
    class="flex flex-col gap-1 mt-2"
    :title="t('CONVERSATION.MESSAGE_BUTTONS_HINT')"
  >
    <div
      v-for="button in buttons"
      :key="button.title"
      class="flex items-center justify-center gap-1.5 px-3 py-1.5 rounded-lg bg-n-alpha-2 text-label-small"
    >
      <span class="size-3.5 shrink-0" :class="button.icon" />
      <span class="break-words">{{ button.title }}</span>
    </div>
    <a
      v-if="link?.url"
      :href="link.url"
      target="_blank"
      rel="noopener noreferrer"
      class="flex items-center justify-center gap-1.5 px-3 py-1.5 rounded-lg bg-n-alpha-2 text-label-small text-n-slate-12 hover:underline"
    >
      <span class="size-3.5 shrink-0 i-lucide-external-link" />
      <span class="break-words">{{ link.displayText || link.url }}</span>
    </a>
    <template v-if="list">
      <div
        class="flex items-center justify-center gap-1.5 px-3 py-1.5 rounded-lg bg-n-alpha-2 text-label-small"
      >
        <span class="size-3.5 shrink-0 i-lucide-list" />
        <span class="break-words">{{ list.button }}</span>
      </div>
      <ul class="flex flex-col gap-1 px-1 mt-1">
        <li
          v-for="row in list.rows || []"
          :key="row.id || row.title"
          class="flex flex-col"
        >
          <span class="text-label-small">{{ row.title }}</span>
          <span v-if="row.description" class="text-label-small text-n-slate-11">
            {{ row.description }}
          </span>
        </li>
      </ul>
    </template>
  </div>
</template>
