<script setup>
import { useI18n } from 'vue-i18n';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// Pricing, logistics and stock details of a variant, edited in place.
defineProps({
  keepsStock: { type: Boolean, default: false },
});
const variant = defineModel({ type: Object, required: true });

const { t } = useI18n();
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="grid grid-cols-2 gap-4 sm:grid-cols-4">
      <Input
        v-model="variant.compare_at_price"
        type="number"
        min="0"
        step="0.01"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.COMPARE_AT_PRICE')"
        :message="t('CATALOG.PRODUCT_FORM.DETAILS.COMPARE_AT_PRICE_HINT')"
      />
      <Input
        v-model="variant.cost"
        type="number"
        min="0"
        step="0.01"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.COST')"
      />
      <Input
        v-model="variant.promotion_starts_at"
        type="datetime-local"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.PROMOTION_STARTS_AT')"
      />
      <Input
        v-model="variant.promotion_ends_at"
        type="datetime-local"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.PROMOTION_ENDS_AT')"
        :message="t('CATALOG.PRODUCT_FORM.DETAILS.PROMOTION_HINT')"
      />
    </div>
    <div class="grid grid-cols-2 gap-4 sm:grid-cols-5">
      <Input
        v-model="variant.barcode"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.BARCODE')"
        placeholder="7891234567895"
      />
      <Input
        v-model="variant.weight"
        type="number"
        min="0"
        step="0.001"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.WEIGHT')"
      />
      <Input
        v-model="variant.length"
        type="number"
        min="0"
        step="0.01"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.LENGTH')"
      />
      <Input
        v-model="variant.width"
        type="number"
        min="0"
        step="0.01"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.WIDTH')"
      />
      <Input
        v-model="variant.height"
        type="number"
        min="0"
        step="0.01"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.HEIGHT')"
      />
    </div>
    <div
      v-if="keepsStock"
      class="grid items-end grid-cols-2 gap-4 sm:grid-cols-4"
    >
      <Input
        v-model="variant.min_stock"
        type="number"
        min="0"
        :label="t('CATALOG.PRODUCT_FORM.DETAILS.MIN_STOCK')"
        :message="t('CATALOG.PRODUCT_FORM.DETAILS.MIN_STOCK_HINT')"
      />
      <label
        class="flex items-center gap-2 pb-2 text-body-main text-n-slate-12 sm:col-span-3"
      >
        <Switch v-model="variant.backorder" />
        {{ t('CATALOG.PRODUCT_FORM.DETAILS.BACKORDER') }}
      </label>
    </div>
  </div>
</template>
