<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import CatalogPaymentOptionsAPI from 'dashboard/api/catalog/paymentOptions';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  PAYMENT_OPTION_ICONS,
  PAYMENT_OPTION_LABEL_LIMIT,
  MAX_CARD_INSTALLMENTS,
} from '../constants';

// The three ways customers pay in conversations, as buttons Cosmos offers: Pix and credit
// card go through the Mercado Pago checkout, paying on delivery needs nothing.
const { t } = useI18n();

const options = ref([]);
const checkoutActive = ref(false);
const placeOrderWithoutPayment = ref(false);
const arrangeLabel = ref('');
const webhookUrl = ref('');
const isLoading = ref(true);
const isSaving = ref(false);

const installmentOptions = Array.from(
  { length: MAX_CARD_INSTALLMENTS },
  (_, index) => ({
    value: index + 1,
    label: t('CATALOG.PAYMENTS.INSTALLMENTS', { count: index + 1 }),
  })
);

const isOff = option => option.requires_checkout && !checkoutActive.value;
const enabledLabels = computed(() =>
  options.value
    .filter(option => option.enabled && !isOff(option))
    .map(option => option.label)
);
// What the customer gets on WhatsApp once saved, as Catalog::PaymentOptions#offered.
// Without Mercado Pago the buttons go out only when the account places orders
// without online payment, with arranging the payment with a seller as the last one.
const previewLabels = computed(() => {
  if (checkoutActive.value && enabledLabels.value.length) {
    return enabledLabels.value;
  }
  if (!placeOrderWithoutPayment.value || !enabledLabels.value.length) {
    return [];
  }
  return [...enabledLabels.value, arrangeLabel.value];
});
// No buttons: Cosmos places the order at once, or hands the sale to a seller.
const previewEmpty = computed(() =>
  placeOrderWithoutPayment.value
    ? t('CATALOG.PAYMENTS.PREVIEW_ARRANGE')
    : t('CATALOG.PAYMENTS.PREVIEW_EMPTY')
);

const setOptions = data => {
  checkoutActive.value = data.checkout_active;
  placeOrderWithoutPayment.value = data.place_order_without_payment;
  arrangeLabel.value = data.arrange_label;
  webhookUrl.value = data.webhook_url;
  options.value = data.options.map(option => ({ ...option }));
};

const fetchOptions = async () => {
  try {
    const { data } = await CatalogPaymentOptionsAPI.get();
    setOptions(data);
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const save = async () => {
  isSaving.value = true;
  try {
    const { data } = await CatalogPaymentOptionsAPI.update(
      Object.fromEntries(
        options.value.map(
          ({ key, enabled, label, max_installments, methods }) => [
            key,
            {
              enabled,
              label,
              max_installments,
              methods:
                methods &&
                Object.fromEntries(
                  methods.map(method => [method.key, method.enabled])
                ),
            },
          ]
        )
      )
    );
    setOptions(data);
    useAlert(t('CATALOG.COMMON.SAVE_SUCCESS'));
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const copyWebhookUrl = async () => {
  await copyTextToClipboard(webhookUrl.value);
  useAlert(t('CATALOG.PAYMENTS.WEBHOOK_COPIED'));
};

onMounted(fetchOptions);
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.PAYMENTS.TITLE')"
    :description="t('CATALOG.PAYMENTS.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        :label="t('CATALOG.COMMON.SAVE')"
        size="sm"
        :is-loading="isSaving"
        @click="save"
      />
    </template>

    <div class="flex flex-col gap-6 lg:flex-row">
      <div class="flex flex-col flex-1 min-w-0 gap-4">
        <div
          class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl"
          :class="
            checkoutActive
              ? 'bg-n-teal-3 text-n-teal-11'
              : 'bg-n-amber-3 text-n-amber-11'
          "
        >
          <span class="flex items-center gap-2 text-body-main">
            <span
              class="size-4 shrink-0"
              :class="
                checkoutActive ? 'i-lucide-circle-check' : 'i-lucide-plug-zap'
              "
            />
            {{
              checkoutActive
                ? t('CATALOG.PAYMENTS.CHECKOUT_CONNECTED')
                : placeOrderWithoutPayment
                  ? t('CATALOG.PAYMENTS.CHECKOUT_DISCONNECTED_ORDERS')
                  : t('CATALOG.PAYMENTS.CHECKOUT_DISCONNECTED')
            }}
          </span>
          <router-link
            :to="{
              name: 'settings_applications_integration',
              params: { integration_id: 'mercado_pago' },
            }"
            class="text-body-main underline"
          >
            {{
              checkoutActive
                ? t('CATALOG.PAYMENTS.MANAGE')
                : t('CATALOG.PAYMENTS.CONNECT')
            }}
          </router-link>
        </div>

        <section
          class="flex flex-col gap-2 p-4 border rounded-xl border-n-weak"
        >
          <span class="text-heading-3 text-n-slate-12">
            {{ t('CATALOG.PAYMENTS.WEBHOOK_TITLE') }}
          </span>
          <span class="text-label-small text-n-slate-11">
            {{ t('CATALOG.PAYMENTS.WEBHOOK_HINT') }}
          </span>
          <div class="flex items-center gap-2">
            <code
              class="flex-1 min-w-0 px-3 py-2 truncate rounded-lg bg-n-alpha-1 text-body-main text-n-slate-12"
            >
              {{ webhookUrl }}
            </code>
            <Button
              :label="t('CATALOG.PAYMENTS.WEBHOOK_COPY')"
              icon="i-lucide-copy"
              size="sm"
              variant="faded"
              color="slate"
              @click="copyWebhookUrl"
            />
          </div>
        </section>

        <section
          v-for="option in options"
          :key="option.key"
          class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
          :class="{ 'opacity-60': isOff(option) }"
        >
          <div class="flex items-start gap-3">
            <span
              class="mt-0.5 size-5 shrink-0 text-n-slate-11"
              :class="PAYMENT_OPTION_ICONS[option.key]"
            />
            <div class="flex flex-col flex-1 min-w-0">
              <span class="text-heading-3 text-n-slate-12">
                {{ t(`CATALOG.PAYMENTS.OPTIONS.${option.key}.TITLE`) }}
              </span>
              <span class="text-label-small text-n-slate-11">
                {{
                  isOff(option)
                    ? t('CATALOG.PAYMENTS.NEEDS_CHECKOUT')
                    : t(`CATALOG.PAYMENTS.OPTIONS.${option.key}.DESCRIPTION`)
                }}
              </span>
            </div>
            <Switch
              v-model="option.enabled"
              :disabled="isOff(option)"
              :aria-label="t(`CATALOG.PAYMENTS.OPTIONS.${option.key}.TITLE`)"
            />
          </div>
          <div class="flex flex-wrap items-end gap-3 ps-8">
            <Input
              v-model="option.label"
              :label="t('CATALOG.PAYMENTS.LABEL')"
              :message="
                t('CATALOG.PAYMENTS.LABEL_HINT', {
                  count: PAYMENT_OPTION_LABEL_LIMIT,
                })
              "
              :maxlength="PAYMENT_OPTION_LABEL_LIMIT"
              class="flex-1 min-w-48"
            />
            <div
              v-if="option.key === 'credit_card'"
              class="flex flex-col gap-1 mb-6"
            >
              <span class="text-label-small text-n-slate-12">
                {{ t('CATALOG.PAYMENTS.MAX_INSTALLMENTS') }}
              </span>
              <Select
                v-model="option.max_installments"
                :options="installmentOptions"
                :aria-label="t('CATALOG.PAYMENTS.MAX_INSTALLMENTS')"
              />
            </div>
          </div>
          <div
            v-if="option.methods"
            class="flex flex-col gap-2 pt-3 border-t ms-8 border-n-weak"
          >
            <span class="text-heading-3 text-n-slate-12">
              {{ t('CATALOG.PAYMENTS.DELIVERY_METHODS') }}
            </span>
            <span class="text-label-small text-n-slate-11">
              {{ t('CATALOG.PAYMENTS.DELIVERY_METHODS_HINT') }}
            </span>
            <label
              v-for="method in option.methods"
              :key="method.key"
              class="flex items-center justify-between gap-2 py-1 cursor-pointer"
            >
              <span class="text-body-main text-n-slate-12">
                {{ method.label }}
              </span>
              <Switch v-model="method.enabled" />
            </label>
          </div>
        </section>
      </div>

      <aside class="flex flex-col gap-3 lg:w-72 shrink-0">
        <span class="text-label-small text-n-slate-11">
          {{ t('CATALOG.PAYMENTS.PREVIEW') }}
        </span>
        <div class="flex flex-col gap-1 p-3 rounded-xl bg-n-alpha-1">
          <div
            class="px-3 py-2 rounded-lg rounded-ss-none bg-n-solid-1 text-body-main text-n-slate-12"
          >
            {{ t('CATALOG.PAYMENTS.PREVIEW_QUESTION') }}
          </div>
          <span
            v-for="label in previewLabels"
            :key="label"
            class="px-3 py-2 text-center rounded-lg bg-n-solid-1 text-body-main text-n-blue-11"
          >
            {{ label }}
          </span>
          <span
            v-if="!previewLabels.length"
            class="px-1 py-2 text-label-small text-n-slate-11"
          >
            {{ previewEmpty }}
          </span>
        </div>
      </aside>
    </div>
  </CatalogPageLayout>
</template>
