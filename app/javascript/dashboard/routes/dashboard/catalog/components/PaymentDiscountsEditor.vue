<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { PAYMENT_METHODS, PAYMENT_DISCOUNT_KINDS } from '../constants';

// The product's price for some payment methods. Removed saved rows stay with _destroy
// until the product is saved.
const discounts = defineModel({ type: Array, required: true });

const { t } = useI18n();

const visible = computed(() => discounts.value.filter(row => !row._destroy));
const kindOptions = computed(() =>
  PAYMENT_DISCOUNT_KINDS.map(value => ({
    value,
    label: t(`CATALOG.PAYMENT_DISCOUNTS.KINDS.${value}`),
  }))
);

const add = () => {
  discounts.value = [
    ...discounts.value,
    { id: null, kind: 'percent', value: '', payment_methods: [] },
  ];
};

const remove = row => {
  discounts.value = row.id
    ? discounts.value.map(item =>
        item === row ? { ...item, _destroy: true } : item
      )
    : discounts.value.filter(item => item !== row);
};

const toggleMethod = (row, method) => {
  row.payment_methods = row.payment_methods.includes(method)
    ? row.payment_methods.filter(item => item !== method)
    : [...row.payment_methods, method];
};
</script>

<template>
  <div class="flex flex-col gap-3">
    <p v-if="!visible.length" class="!m-0 text-body-main text-n-slate-11">
      {{ t('CATALOG.PAYMENT_DISCOUNTS.EMPTY') }}
    </p>
    <div
      v-for="(row, index) in visible"
      :key="row.id || `new-${index}`"
      class="flex flex-col gap-3 p-3 border rounded-lg border-n-weak"
    >
      <div class="flex flex-wrap gap-1.5">
        <button
          v-for="method in PAYMENT_METHODS"
          :key="method.value"
          type="button"
          class="flex items-center gap-1.5 px-2 py-1 rounded-lg text-label-small outline outline-1 -outline-offset-1"
          :class="
            row.payment_methods.includes(method.value)
              ? 'outline-n-brand bg-n-brand/5 text-n-slate-12'
              : 'outline-n-weak text-n-slate-11 hover:bg-n-alpha-1'
          "
          :aria-pressed="row.payment_methods.includes(method.value)"
          @click="toggleMethod(row, method.value)"
        >
          <span class="size-3.5" :class="method.icon" />
          {{ t(`CATALOG.PAYMENT_METHODS.${method.value}`) }}
        </button>
      </div>
      <div class="grid grid-cols-[1fr_1fr_auto] items-end gap-3">
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.PAYMENT_DISCOUNTS.KIND') }}
          <Select v-model="row.kind" :options="kindOptions" />
        </label>
        <Input
          v-model="row.value"
          type="number"
          min="0"
          step="0.01"
          :label="
            row.kind === 'price'
              ? t('CATALOG.PAYMENT_DISCOUNTS.PRICE')
              : t('CATALOG.PAYMENT_DISCOUNTS.PERCENT')
          "
        />
        <Button
          icon="i-lucide-trash-2"
          variant="ghost"
          color="ruby"
          size="sm"
          :aria-label="t('CATALOG.COMMON.DELETE')"
          @click="remove(row)"
        />
      </div>
    </div>
    <Button
      icon="i-lucide-plus"
      :label="t('CATALOG.PAYMENT_DISCOUNTS.ADD')"
      variant="faded"
      size="sm"
      class="self-start"
      @click="add"
    />
  </div>
</template>
