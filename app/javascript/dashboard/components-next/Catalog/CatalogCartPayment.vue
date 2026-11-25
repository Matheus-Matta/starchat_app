<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { PAYMENT_METHODS } from 'dashboard/routes/dashboard/catalog/constants';

// How the customer will pay, as at a point of sale. It goes into the summary and the order.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const conversationId = computed(() => props.conversationId);
const { cart, choosePayment } = useCatalogCart(conversationId);

const changeFor = ref('');

const method = computed(() => cart.value?.payment_method);
const payOnDelivery = computed(() => Boolean(cart.value?.pay_on_delivery));

const save = changes =>
  choosePayment({
    paymentMethod: method.value,
    payOnDelivery: payOnDelivery.value,
    changeFor: changeFor.value,
    ...changes,
  });

const chooseMethod = value => {
  if (value !== method.value) save({ paymentMethod: value });
};

const saveChangeFor = () => {
  if (Number(changeFor.value || 0) !== Number(cart.value?.change_for || 0)) {
    save({});
  }
};

watch(
  () => cart.value?.change_for,
  value => {
    changeFor.value = value ? String(Number(value)) : '';
  },
  { immediate: true }
);
</script>

<template>
  <section class="flex flex-col gap-2 p-3 border rounded-xl border-n-weak">
    <span class="text-label-small text-n-slate-11">
      {{ t('CATALOG.PAYMENT.TITLE') }}
    </span>
    <div class="grid grid-cols-2 gap-1.5">
      <button
        v-for="option in PAYMENT_METHODS"
        :key="option.value"
        type="button"
        class="flex items-center gap-1.5 px-2 py-1.5 rounded-lg text-start text-label-small leading-tight outline outline-1 -outline-offset-1"
        :class="
          method === option.value
            ? 'outline-n-brand bg-n-brand/5 text-n-slate-12'
            : 'outline-n-weak text-n-slate-11 hover:bg-n-alpha-1'
        "
        :aria-pressed="method === option.value"
        @click="chooseMethod(option.value)"
      >
        <span
          class="size-4 shrink-0"
          :class="[
            option.icon,
            method === option.value ? 'text-n-brand' : 'text-n-slate-10',
          ]"
        />
        <span class="min-w-0">
          {{ t(`CATALOG.PAYMENT_METHODS.${option.value}`) }}
        </span>
      </button>
    </div>
    <label class="flex items-center justify-between gap-2 cursor-pointer">
      <span class="text-body-main text-n-slate-12">
        {{
          cart.freight
            ? t('CATALOG.PAYMENT.ON_DELIVERY')
            : t('CATALOG.PAYMENT.ON_PICKUP')
        }}
      </span>
      <Switch
        :model-value="payOnDelivery"
        @update:model-value="save({ payOnDelivery: $event })"
      />
    </label>
    <div
      v-if="method === 'cash'"
      class="flex items-center justify-between gap-2"
    >
      <span class="text-body-main text-n-slate-12">
        {{ t('CATALOG.PAYMENT.CHANGE_FOR') }}
      </span>
      <Input
        v-model="changeFor"
        type="number"
        min="0"
        step="0.01"
        class="w-32"
        :custom-input-class="['h-8 text-end']"
        :placeholder="t('CATALOG.PAYMENT.CHANGE_FOR_PLACEHOLDER')"
        :aria-label="t('CATALOG.PAYMENT.CHANGE_FOR')"
        @blur="saveChangeFor"
        @enter="saveChangeFor"
      />
    </div>
  </section>
</template>
