<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCatalogCart } from 'dashboard/composables/useCatalogCart';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { formatPrice } from 'dashboard/routes/dashboard/catalog/helpers';

// The coupon the customer brought. The discount follows the cart; when a change leaves the
// coupon out of its rules, it stays applied with why and takes nothing off.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const conversationId = computed(() => props.conversationId);
const { cart, applyCoupon, removeCoupon } = useCatalogCart(conversationId);

const code = ref('');
const isApplying = ref(false);

const apply = async () => {
  isApplying.value = true;
  if (await applyCoupon(code.value.trim())) code.value = '';
  isApplying.value = false;
};
</script>

<template>
  <section class="flex flex-col gap-2 p-3 border rounded-xl border-n-weak">
    <span class="text-label-small text-n-slate-11">
      {{ t('CATALOG.COUPON_CART.TITLE') }}
    </span>
    <div
      v-if="cart.coupon_code"
      class="flex items-center justify-between gap-2"
    >
      <div class="flex flex-col min-w-0">
        <span class="text-body-main text-n-slate-12">
          {{ cart.coupon_code }}
        </span>
        <span
          class="text-label-small"
          :class="cart.coupon_error ? 'text-n-amber-11' : 'text-n-teal-11'"
        >
          {{
            cart.coupon_error ||
            t('CATALOG.COUPON_CART.DISCOUNT', {
              value: formatPrice(cart.coupon_discount),
            })
          }}
        </span>
      </div>
      <Button
        icon="i-lucide-x"
        variant="ghost"
        color="slate"
        size="xs"
        :aria-label="t('CATALOG.COUPON_CART.REMOVE')"
        @click="removeCoupon"
      />
    </div>
    <form v-else class="flex items-center gap-2" @submit.prevent="apply">
      <Input
        v-model="code"
        class="flex-1"
        :placeholder="t('CATALOG.COUPON_CART.PLACEHOLDER')"
      />
      <Button
        type="submit"
        :label="t('CATALOG.COUPON_CART.APPLY')"
        variant="faded"
        size="sm"
        :is-loading="isApplying"
        :disabled="!code.trim()"
      />
    </form>
  </section>
</template>
