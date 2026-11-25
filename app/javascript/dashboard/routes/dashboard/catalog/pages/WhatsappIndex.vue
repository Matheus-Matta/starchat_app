<script setup>
import { ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CatalogWhatsappInboxesAPI from 'dashboard/api/catalog/whatsappInboxes';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import WhatsappCatalogSettings from 'dashboard/components-next/Catalog/WhatsappCatalogSettings.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();

const inboxes = ref([]);
const isLoading = ref(true);

const fetchInboxes = async () => {
  try {
    const { data } = await CatalogWhatsappInboxesAPI.get();
    inboxes.value = data.payload;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

onMounted(fetchInboxes);
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.WHATSAPP.TITLE')"
    :description="t('CATALOG.WHATSAPP.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        icon="i-lucide-refresh-cw"
        :label="t('CATALOG.IMPORTS.REFRESH')"
        variant="faded"
        color="slate"
        size="sm"
        @click="fetchInboxes"
      />
    </template>
    <p v-if="!inboxes.length" class="py-20 text-center text-n-slate-11">
      {{ t('CATALOG.WHATSAPP.EMPTY') }}
    </p>
    <div class="flex flex-col gap-6">
      <section
        v-for="inbox in inboxes"
        :key="inbox.id"
        class="flex flex-col gap-2"
      >
        <div class="flex items-baseline gap-2">
          <span class="text-heading-3 text-n-slate-12">{{ inbox.name }}</span>
          <span class="text-label-small text-n-slate-10">
            {{ inbox.phone_number }}
          </span>
        </div>
        <WhatsappCatalogSettings :inbox="inbox" />
      </section>
    </div>
  </CatalogPageLayout>
</template>
