<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import CatalogOrdersAPI from 'dashboard/api/catalog/orders';
import CatalogPaymentOptionsAPI from 'dashboard/api/catalog/paymentOptions';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogOrderStatusBadge from 'dashboard/components-next/Catalog/CatalogOrderStatusBadge.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { formatAddress, formatCurrency, formatDateTime } from '../helpers';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import OrderShipments from '../components/OrderShipments.vue';
import OrderItemsTable from '../components/OrderItemsTable.vue';
import ProductFormSection from '../components/ProductFormSection.vue';
import {
  CHECKOUT_PAYMENT_OPTIONS,
  ORDER_ATTACHMENT_ACCEPT,
  ORDER_SOURCE_ICONS,
  PAYMENT_METHODS,
  PAYMENT_OPTION_ICONS,
} from '../constants';

const props = defineProps({
  orderId: { type: [Number, String], required: true },
});

const NOTES_MAX_LENGTH = 2000;

const { t, locale } = useI18n();
const router = useRouter();
const { accountId } = useAccount();

const order = ref(null);
const isLoading = ref(true);
const isSaving = ref(false);
const discount = ref('');
const notes = ref('');
const payment = ref({});
const cancelReason = ref('');
const paymentDialogRef = ref(null);
const cancelDialogRef = ref(null);
const receiptInputRef = ref(null);
const attachmentInputRef = ref(null);

const money = value => formatCurrency(value, locale.value);
const methodLabel = method => t(`CATALOG.PAYMENT_METHODS.${method}`);
const methodIcon = method =>
  PAYMENT_METHODS.find(option => option.value === method)?.icon;
const methodOptions = computed(() =>
  PAYMENT_METHODS.map(({ value }) => ({ value, label: methodLabel(value) }))
);

const isOpen = computed(() => order.value?.status === 'open');
const isCancelled = computed(() => order.value?.status === 'cancelled');
const hasBalance = computed(
  () => !isCancelled.value && Number(order.value?.balance_due) > 0
);
const isFinished = computed(() =>
  ['delivered', 'picked_up', 'cancelled'].includes(
    order.value?.fulfillment_status
  )
);

// The next fulfillment steps, as the server allows them: shipping for orders that
// deliver, picking up at the store for the others.
const nextSteps = computed(() => {
  if (order.value?.status !== 'confirmed') return [];
  const { fulfillment_status: fulfillment, delivers } = order.value;
  if (fulfillment === 'pending') {
    return delivers ? ['ready'] : ['ready', 'picked_up'];
  }
  if (fulfillment === 'ready') return [delivers ? 'shipped' : 'picked_up'];
  if (fulfillment === 'shipped') return ['delivered'];
  return [];
});

const contactLink = computed(() => ({
  name: 'contacts_edit',
  params: { contactId: order.value.contact_id },
}));

// Where the order stands, as the marketplaces show it: each step lights up once done.
const progressSteps = computed(() => {
  const {
    created_at: createdAt,
    confirmed_at: confirmedAt,
    payment_status: paymentStatus,
    ready_at: readyAt,
    shipped_at: shippedAt,
    delivered_at: deliveredAt,
    delivers,
  } = order.value;
  return [
    { key: 'CREATED', done: Boolean(createdAt) },
    { key: 'CONFIRMED', done: Boolean(confirmedAt) },
    { key: 'PAID', done: paymentStatus === 'paid' },
    { key: 'READY', done: Boolean(readyAt) },
    ...(delivers ? [{ key: 'SHIPPED', done: Boolean(shippedAt) }] : []),
    { key: delivers ? 'DELIVERED' : 'PICKED_UP', done: Boolean(deliveredAt) },
  ];
});

const conversationLink = computed(() =>
  frontendURL(
    conversationUrl({
      accountId: accountId.value,
      id: order.value.conversation_id,
    })
  )
);

const eventLabel = event =>
  t(`CATALOG.ORDERS.EVENTS.${event.event}`, { detail: event.detail });
const eventAuthor = event => {
  if (event.user_name) return t('CATALOG.ORDERS.BY', { name: event.user_name });
  if (event.source === 'mercado_pago')
    return t('CATALOG.ORDERS.BY_MERCADO_PAGO');
  return event.source === 'ai' ? t('CATALOG.ORDERS.BY_COSMOS') : '';
};

const setOrder = data => {
  order.value = data;
  discount.value = String(Number(data.discount));
  notes.value = data.notes || '';
};

const fetchOrder = async () => {
  try {
    const { data } = await CatalogOrdersAPI.show(props.orderId);
    setOrder(data);
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

// Resolves to whether the server took the change; refusals are shown as alerts.
const run = async request => {
  isSaving.value = true;
  try {
    const { data } = await request();
    setOrder(data);
    return true;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
    return false;
  } finally {
    isSaving.value = false;
  }
};

const confirmOrder = () => run(() => CatalogOrdersAPI.confirm(order.value.id));
const advance = step =>
  run(() => CatalogOrdersAPI.advance(order.value.id, step));

const saveDetails = async changes => {
  if (await run(() => CatalogOrdersAPI.update(order.value.id, changes))) {
    useAlert(t('CATALOG.COMMON.SAVE_SUCCESS'));
  }
};

// The order's chosen method and what is left to pay come filled in. The change the
// customer asked for is for the whole order, so it fills in only the first payment.
const openPayment = () => {
  const {
    payment_method: method,
    balance_due: balance,
    change_for: changeFor,
    payments,
  } = order.value;
  payment.value = {
    paymentMethod: method || PAYMENT_METHODS[0].value,
    amount: String(Number(balance)),
    tenderedAmount:
      changeFor && !payments.length ? String(Number(changeFor)) : '',
    reference: '',
    receipt: null,
  };
  paymentDialogRef.value.open();
};

const isCash = computed(() => payment.value.paymentMethod === 'cash');
const paymentChange = computed(() => {
  const change =
    Number(payment.value.tenderedAmount) - Number(payment.value.amount);
  return isCash.value && change > 0 ? change : 0;
});

const pickReceipt = event => {
  [payment.value.receipt] = event.target.files;
};

const registerPayment = async () => {
  const { tenderedAmount, ...rest } = payment.value;
  const saved = await run(() =>
    CatalogOrdersAPI.addPayment(order.value.id, {
      ...rest,
      tenderedAmount: isCash.value ? tenderedAmount : '',
    })
  );
  if (saved) paymentDialogRef.value.close();
};

const removePayment = paymentId =>
  run(() => CatalogOrdersAPI.removePayment(order.value.id, paymentId));

const attachFile = async event => {
  const [file] = event.target.files;
  event.target.value = '';
  if (file)
    await run(() => CatalogOrdersAPI.addAttachment(order.value.id, file));
};

const removeAttachment = attachmentId =>
  run(() => CatalogOrdersAPI.removeAttachment(order.value.id, attachmentId));

// Pix and credit card go through the Mercado Pago checkout, when it is connected and the
// option is on; the link reaches the customer in the conversation.
const checkoutOptions = ref([]);
const fetchCheckoutOptions = async () => {
  const { data } = await CatalogPaymentOptionsAPI.get();
  checkoutOptions.value = data.options.filter(
    option => option.available && CHECKOUT_PAYMENT_OPTIONS.includes(option.key)
  );
};
const canSendLink = computed(
  () => hasBalance.value && order.value.conversation_id
);
const checkoutLabel = computed(
  () =>
    checkoutOptions.value.find(
      option => option.key === order.value?.checkout?.option
    )?.label || order.value?.checkout?.option
);

const sendPaymentLink = async option => {
  if (
    await run(() => CatalogOrdersAPI.sendPaymentLink(order.value.id, option))
  ) {
    useAlert(t('CATALOG.ORDERS.LINK_SENT'));
  }
};

const copyCheckoutLink = async () => {
  await copyTextToClipboard(order.value.checkout.url);
  useAlert(t('CATALOG.ORDERS.LINK_COPIED'));
};

const openCancel = () => {
  cancelReason.value = '';
  cancelDialogRef.value.open();
};

const cancelOrder = async () => {
  const saved = await run(() =>
    CatalogOrdersAPI.cancel(order.value.id, cancelReason.value)
  );
  if (saved) cancelDialogRef.value.close();
};

const backToOrders = () => router.push({ name: 'catalog_orders_index' });

// What moves the order forward, shown in the header and in the footer.
const primaryActions = computed(() => [
  ...(hasBalance.value
    ? [
        {
          key: 'payment',
          label: t('CATALOG.ORDERS.ACTIONS.PAYMENT'),
          icon: 'i-lucide-banknote',
          variant: 'faded',
          color: 'slate',
          run: openPayment,
        },
      ]
    : []),
  ...(isOpen.value
    ? [
        {
          key: 'confirm',
          label: t('CATALOG.ORDERS.ACTIONS.CONFIRM'),
          icon: 'i-lucide-check',
          loading: true,
          run: confirmOrder,
        },
      ]
    : []),
  ...nextSteps.value.map(step => ({
    key: step,
    label: t(`CATALOG.ORDERS.ACTIONS.${step.toUpperCase()}`),
    loading: true,
    run: () => advance(step),
  })),
]);

watch(() => props.orderId, fetchOrder, { immediate: true });
fetchCheckoutOptions();
</script>

<template>
  <CatalogPageLayout
    :kicker="t('CATALOG.ORDERS.KICKER')"
    :title="order ? t('CATALOG.ORDERS.NUMBER', { number: order.number }) : ''"
    :description="
      order
        ? `${formatDateTime(order.created_at, locale)} · ${t(`CATALOG.ORDERS.SOURCES.${order.source}`)}`
        : ''
    "
    :is-loading="isLoading"
  >
    <template v-if="order" #actions>
      <Button
        :label="t('CATALOG.ORDERS.BACK')"
        icon="i-lucide-arrow-left"
        variant="outline"
        color="slate"
        size="sm"
        @click="backToOrders"
      />
      <Button
        v-for="action in primaryActions"
        :key="action.key"
        :label="action.label"
        :icon="action.icon"
        :variant="action.variant"
        :color="action.color"
        size="sm"
        :is-loading="action.loading && isSaving"
        :disabled="isSaving"
        @click="action.run"
      />
    </template>

    <div v-if="order" class="flex flex-col gap-4">
      <ProductFormSection :title="t('CATALOG.ORDERS.DETAILS')">
        <template #actions>
          <CatalogOrderStatusBadge :status="order.overall_status" />
          <CatalogOrderStatusBadge :status="order.payment_status" payment />
        </template>
        <ol v-if="!isCancelled" class="flex items-start !m-0 list-none">
          <li
            v-for="(step, index) in progressSteps"
            :key="step.key"
            class="relative flex flex-col items-center flex-1 gap-1.5 text-center"
          >
            <span
              v-if="index"
              class="absolute top-3 h-0.5 -translate-y-1/2 end-1/2 w-full"
              :class="step.done ? 'bg-n-teal-9' : 'bg-n-slate-6'"
            />
            <span
              class="relative grid rounded-full size-6 place-items-center"
              :class="
                step.done
                  ? 'bg-n-teal-9 text-white'
                  : 'bg-n-slate-3 text-n-slate-10 outline outline-1 outline-n-slate-6'
              "
            >
              <span
                :class="step.done ? 'i-lucide-check' : 'i-lucide-circle'"
                class="size-3.5"
              />
            </span>
            <span
              class="text-label-small"
              :class="step.done ? 'text-n-slate-12' : 'text-n-slate-10'"
            >
              {{ t(`CATALOG.ORDERS.PROGRESS.${step.key}`) }}
            </span>
          </li>
        </ol>
        <p
          v-if="order.cancel_reason"
          class="!m-0 px-3 py-2 rounded-lg text-body-main bg-n-ruby-3 text-n-ruby-11"
        >
          {{
            t('CATALOG.ORDERS.CANCELLED_REASON', {
              reason: order.cancel_reason,
            })
          }}
        </p>
        <dl class="grid gap-x-6 gap-y-4 !m-0 sm:grid-cols-2">
          <div class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.CUSTOMER') }}
            </dt>
            <dd class="flex items-center gap-2.5 !m-0 min-w-0">
              <Avatar :name="order.customer_name" :size="28" rounded-full />
              <router-link
                v-if="order.contact_id"
                v-tooltip.top="t('CATALOG.ORDERS.OPEN_CONTACT')"
                :to="contactLink"
                class="flex items-center gap-1 truncate text-label text-n-blue-11 hover:underline"
              >
                {{ order.customer_name }}
                <span class="i-lucide-external-link size-3.5 shrink-0" />
              </router-link>
              <span v-else class="truncate text-label text-n-slate-12">
                {{ order.customer_name }}
              </span>
            </dd>
          </div>
          <div class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.DOCUMENT') }}
            </dt>
            <dd class="!m-0 text-body-main text-n-slate-12">
              {{ order.customer_document || t('CATALOG.ORDERS.NO_DOCUMENT') }}
            </dd>
          </div>
          <div v-if="order.customer_phone" class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.PHONE') }}
            </dt>
            <dd class="!m-0 text-body-main text-n-slate-12">
              {{ order.customer_phone }}
            </dd>
          </div>
          <div v-if="order.customer_email" class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.EMAIL') }}
            </dt>
            <dd class="!m-0 text-body-main text-n-slate-12 break-all">
              {{ order.customer_email }}
            </dd>
          </div>
          <div class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.TABLE.SOURCE') }}
            </dt>
            <dd
              class="flex items-center gap-1.5 !m-0 text-body-main text-n-slate-12"
            >
              <span
                class="size-4 text-n-slate-10"
                :class="ORDER_SOURCE_ICONS[order.source]"
              />
              {{ t(`CATALOG.ORDERS.SOURCES.${order.source}`) }}
            </dd>
          </div>
          <div class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.TABLE.DATE') }}
            </dt>
            <dd class="!m-0 text-body-main text-n-slate-12">
              {{ formatDateTime(order.created_at, locale) }}
            </dd>
          </div>
          <div v-if="order.conversation_id" class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.TABLE.CONVERSATION') }}
            </dt>
            <dd class="!m-0">
              <router-link
                :to="conversationLink"
                class="text-body-main text-n-blue-11 hover:underline"
              >
                {{
                  t('CATALOG.ORDERS.CONVERSATION', {
                    id: order.conversation_id,
                  })
                }}
              </router-link>
            </dd>
          </div>
          <div v-if="order.seller_name" class="flex flex-col gap-1">
            <dt class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.SELLER') }}
            </dt>
            <dd class="!m-0 text-body-main text-n-slate-12">
              {{ order.seller_name }}
            </dd>
          </div>
        </dl>
      </ProductFormSection>

      <ProductFormSection :title="t('CATALOG.ORDERS.ITEMS')">
        <div class="overflow-x-auto border rounded-lg border-n-weak">
          <OrderItemsTable :items="order.items" />
        </div>
      </ProductFormSection>

      <ProductFormSection :title="t('CATALOG.ORDERS.TOTALS')">
        <div class="grid gap-6 md:grid-cols-2">
          <div class="flex flex-col gap-2">
            <span class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.PAYMENT_CHOICE') }}
            </span>
            <span
              v-if="order.payment_method"
              class="flex items-center gap-2 text-body-main text-n-slate-12"
            >
              <span
                class="size-4 shrink-0 text-n-slate-10"
                :class="methodIcon(order.payment_method)"
              />
              {{ methodLabel(order.payment_method) }}
            </span>
            <span v-else class="text-body-main text-n-slate-11">-</span>
            <span
              v-if="order.pay_on_delivery"
              class="self-start px-1.5 rounded-md text-label-small bg-n-amber-3 text-n-amber-11"
            >
              {{
                order.delivers
                  ? t('CATALOG.PAYMENT.ON_DELIVERY')
                  : t('CATALOG.PAYMENT.ON_PICKUP')
              }}
            </span>
            <span
              v-if="order.change_for"
              class="text-label-small text-n-slate-11"
            >
              {{
                t('CATALOG.PAYMENT.CHANGE_FOR_HINT', {
                  amount: money(order.change_for),
                })
              }}
            </span>
          </div>
          <div class="flex flex-col gap-1.5 p-3 rounded-lg bg-n-alpha-1">
            <div class="flex justify-between text-body-main text-n-slate-11">
              <span>{{ t('CATALOG.ORDERS.SUBTOTAL') }}</span>
              <span>{{ money(order.subtotal) }}</span>
            </div>
            <div
              v-if="order.freight"
              class="flex justify-between text-body-main text-n-slate-11"
            >
              <span>
                {{ t('CATALOG.ORDERS.FREIGHT', { name: order.freight.name }) }}
              </span>
              <span>{{ money(order.freight_value) }}</span>
            </div>
            <div
              v-if="Number(order.discount) || isOpen"
              class="flex items-center justify-between gap-2 text-body-main text-n-slate-11"
            >
              <span>
                {{
                  order.coupon_code
                    ? t('CATALOG.ORDERS.COUPON_DISCOUNT', {
                        code: order.coupon_code,
                      })
                    : t('CATALOG.ORDERS.DISCOUNT')
                }}
              </span>
              <form
                v-if="isOpen"
                class="flex items-center gap-1"
                @submit.prevent="saveDetails({ discount })"
              >
                <Input
                  v-model="discount"
                  type="number"
                  min="0"
                  step="0.01"
                  class="w-28"
                  :custom-input-class="['h-7 text-end']"
                  :aria-label="t('CATALOG.ORDERS.DISCOUNT')"
                />
                <Button
                  type="submit"
                  icon="i-lucide-check"
                  variant="ghost"
                  size="xs"
                  :disabled="isSaving"
                  :aria-label="t('CATALOG.COMMON.SAVE')"
                />
              </form>
              <span v-else>- {{ money(order.discount) }}</span>
            </div>
            <div
              class="flex items-baseline justify-between pt-1.5 mt-0.5 border-t border-n-weak text-n-slate-12"
            >
              <span class="text-label">{{ t('CATALOG.ORDERS.TOTAL') }}</span>
              <span class="text-heading-2">{{ money(order.total) }}</span>
            </div>
            <div class="flex justify-between text-body-main text-n-slate-11">
              <span>{{ t('CATALOG.ORDERS.PAID') }}</span>
              <span>{{ money(order.paid_amount) }}</span>
            </div>
            <div
              v-if="Number(order.balance_due) && !isCancelled"
              class="flex justify-between text-body-main text-n-amber-11"
            >
              <span>{{ t('CATALOG.ORDERS.BALANCE_DUE') }}</span>
              <span>{{ money(order.balance_due) }}</span>
            </div>
          </div>
        </div>
      </ProductFormSection>

      <ProductFormSection :title="t('CATALOG.ORDERS.PAYMENTS')">
        <template v-if="canSendLink || hasBalance" #actions>
          <template v-if="canSendLink">
            <Button
              v-for="option in checkoutOptions"
              :key="option.key"
              :label="
                t('CATALOG.ORDERS.SEND_LINK_OPTION', { option: option.label })
              "
              :icon="PAYMENT_OPTION_ICONS[option.key]"
              variant="faded"
              color="slate"
              size="xs"
              :disabled="isSaving"
              @click="sendPaymentLink(option.key)"
            />
          </template>
          <Button
            v-if="hasBalance"
            :label="t('CATALOG.ORDERS.ACTIONS.PAYMENT')"
            icon="i-lucide-banknote"
            variant="faded"
            color="slate"
            size="xs"
            :disabled="isSaving"
            @click="openPayment"
          />
        </template>
        <div
          v-if="order.checkout && hasBalance"
          class="flex flex-wrap items-center gap-2 px-3 py-2 rounded-lg bg-n-alpha-1"
        >
          <span class="i-lucide-link size-4 text-n-slate-10 shrink-0" />
          <div class="flex flex-col flex-1 min-w-0">
            <span class="text-body-main text-n-slate-12">
              {{ t('CATALOG.ORDERS.CHECKOUT_LINK', { option: checkoutLabel }) }}
            </span>
            <span class="truncate text-label-small text-n-slate-10">
              {{ formatDateTime(order.checkout.created_at, locale) }} ·
              {{ money(order.checkout.amount) }}
            </span>
          </div>
          <a
            :href="order.checkout.url"
            target="_blank"
            rel="noopener noreferrer"
            class="text-label-small text-n-blue-11 hover:underline"
          >
            {{ t('CATALOG.ORDERS.OPEN_LINK') }}
          </a>
          <Button
            v-tooltip.top="t('CATALOG.ORDERS.COPY_LINK')"
            icon="i-lucide-copy"
            variant="ghost"
            color="slate"
            size="xs"
            :aria-label="t('CATALOG.ORDERS.COPY_LINK')"
            @click="copyCheckoutLink"
          />
        </div>
        <p
          v-if="!order.payments.length"
          class="!m-0 text-body-main text-n-slate-11"
        >
          {{ t('CATALOG.ORDERS.NO_PAYMENTS') }}
        </p>
        <ul
          v-else
          class="flex flex-col !m-0 list-none border divide-y rounded-lg divide-n-weak border-n-weak"
        >
          <li
            v-for="item in order.payments"
            :key="item.id"
            class="flex items-center gap-3 px-4 py-2.5"
          >
            <span
              class="size-5 shrink-0 text-n-slate-10"
              :class="methodIcon(item.payment_method)"
            />
            <div class="flex flex-col flex-1 min-w-0">
              <span class="text-label text-n-slate-12">
                {{ methodLabel(item.payment_method) }}
              </span>
              <span class="text-label-small text-n-slate-10">
                {{ formatDateTime(item.paid_at, locale) }}
                <template v-if="item.created_by_name">
                  {{ t('CATALOG.ORDERS.BY', { name: item.created_by_name }) }}
                </template>
                <template v-if="item.reference">
                  · {{ item.reference }}
                </template>
                <template v-if="Number(item.change_amount)">
                  ·
                  {{
                    t('CATALOG.ORDERS.CHANGE', {
                      amount: money(item.change_amount),
                    })
                  }}
                </template>
              </span>
            </div>
            <a
              v-if="item.receipt_url"
              :href="item.receipt_url"
              target="_blank"
              rel="noopener noreferrer"
              class="flex items-center gap-1 text-label-small text-n-blue-11 hover:underline shrink-0"
            >
              <span class="i-lucide-paperclip" />
              {{ t('CATALOG.ORDERS.RECEIPT') }}
            </a>
            <span class="w-28 text-label text-end text-n-slate-12 shrink-0">
              {{ money(item.amount) }}
            </span>
            <Button
              v-if="!isCancelled"
              v-tooltip.top="t('CATALOG.ORDERS.REMOVE_PAYMENT')"
              icon="i-lucide-undo-2"
              variant="ghost"
              color="ruby"
              size="xs"
              :disabled="isSaving"
              :aria-label="t('CATALOG.ORDERS.REMOVE_PAYMENT')"
              @click="removePayment(item.id)"
            />
          </li>
        </ul>
      </ProductFormSection>

      <OrderShipments :order="order" @updated="setOrder" />

      <ProductFormSection :title="t('CATALOG.ORDERS.ADDRESSES')">
        <div class="grid gap-6 md:grid-cols-2">
          <div class="flex flex-col gap-1">
            <span class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.DELIVERY') }}
            </span>
            <template v-if="order.delivers">
              <span class="text-body-main text-n-slate-12">
                {{ formatAddress(order.delivery_address) }}
              </span>
              <span
                v-if="order.freight"
                class="text-label-small text-n-slate-11"
              >
                {{
                  order.freight.to_arrange
                    ? order.freight.name
                    : t(
                        'CATALOG.ORDERS.LEAD_DAYS',
                        {
                          name: order.freight.name,
                          count: order.freight.lead_days,
                        },
                        order.freight.lead_days
                      )
                }}
              </span>
            </template>
            <span v-else class="text-body-main text-n-slate-12">
              {{ t('CATALOG.ORDERS.PICKUP') }}
            </span>
          </div>
          <div class="flex flex-col gap-1">
            <span class="text-label-small text-n-slate-11">
              {{ t('CATALOG.ORDERS.BILLING') }}
            </span>
            <span class="text-body-main text-n-slate-12">
              {{
                order.billing_address
                  ? formatAddress(order.billing_address)
                  : '-'
              }}
            </span>
          </div>
        </div>
      </ProductFormSection>

      <ProductFormSection :title="t('CATALOG.ORDERS.ATTACHMENTS')">
        <template #actions>
          <Button
            :label="t('CATALOG.ORDERS.ADD_ATTACHMENT')"
            icon="i-lucide-paperclip"
            variant="faded"
            color="slate"
            size="xs"
            :disabled="isSaving"
            @click="attachmentInputRef.click()"
          />
        </template>
        <input
          ref="attachmentInputRef"
          type="file"
          :accept="ORDER_ATTACHMENT_ACCEPT"
          class="hidden"
          @change="attachFile"
        />
        <p
          v-if="!order.attachments.length"
          class="!m-0 text-body-main text-n-slate-11"
        >
          {{ t('CATALOG.ORDERS.NO_ATTACHMENTS') }}
        </p>
        <ul
          v-else
          class="flex flex-col !m-0 list-none border divide-y rounded-lg divide-n-weak border-n-weak"
        >
          <li
            v-for="attachment in order.attachments"
            :key="attachment.id"
            class="flex items-center gap-3 px-4 py-2.5"
          >
            <span
              class="size-5 shrink-0 text-n-slate-10"
              :class="
                attachment.content_type?.startsWith('image/')
                  ? 'i-lucide-image'
                  : 'i-lucide-file-text'
              "
            />
            <div class="flex flex-col flex-1 min-w-0">
              <a
                :href="attachment.url"
                target="_blank"
                rel="noopener noreferrer"
                class="truncate text-body-main text-n-blue-11 hover:underline"
              >
                {{ attachment.filename }}
              </a>
              <span class="text-label-small text-n-slate-10">
                {{ formatDateTime(attachment.created_at, locale) }}
              </span>
            </div>
            <Button
              v-tooltip.top="t('CATALOG.ORDERS.REMOVE_ATTACHMENT')"
              icon="i-lucide-trash-2"
              variant="ghost"
              color="ruby"
              size="xs"
              :disabled="isSaving"
              :aria-label="t('CATALOG.ORDERS.REMOVE_ATTACHMENT')"
              @click="removeAttachment(attachment.id)"
            />
          </li>
        </ul>
      </ProductFormSection>

      <ProductFormSection :title="t('CATALOG.ORDERS.NOTES')">
        <TextArea
          v-model="notes"
          :placeholder="t('CATALOG.ORDERS.NOTES_PLACEHOLDER')"
          :max-length="NOTES_MAX_LENGTH"
          auto-height
        />
        <Button
          :label="t('CATALOG.ORDERS.SAVE_NOTES')"
          variant="faded"
          color="slate"
          size="sm"
          class="self-end"
          :disabled="isSaving || notes === (order.notes || '')"
          @click="saveDetails({ notes })"
        />
      </ProductFormSection>

      <ProductFormSection :title="t('CATALOG.ORDERS.HISTORY')" collapsible>
        <ol class="flex flex-col gap-3 !m-0 list-none">
          <li
            v-for="(event, index) in [...order.history].reverse()"
            :key="index"
            class="flex gap-2"
          >
            <span
              class="mt-1.5 rounded-full size-2 shrink-0"
              :class="index === 0 ? 'bg-n-brand' : 'bg-n-slate-7'"
            />
            <div class="flex flex-col min-w-0">
              <span class="text-body-main text-n-slate-12">
                {{ eventLabel(event) }}
              </span>
              <span class="text-label-small text-n-slate-10">
                {{ formatDateTime(event.at, locale) }}
                {{ eventAuthor(event) }}
              </span>
            </div>
          </li>
        </ol>
      </ProductFormSection>

      <footer
        v-if="!isFinished || primaryActions.length"
        class="sticky bottom-0 z-10 flex items-center justify-between gap-3 px-5 py-3 border shadow-md rounded-xl border-n-weak bg-n-solid-1/95 backdrop-blur"
      >
        <Button
          v-if="!isFinished"
          :label="t('CATALOG.ORDERS.ACTIONS.CANCEL')"
          variant="faded"
          color="ruby"
          size="sm"
          :disabled="isSaving"
          @click="openCancel"
        />
        <div class="flex flex-wrap justify-end gap-2 ms-auto">
          <Button
            :label="t('CATALOG.ORDERS.BACK')"
            variant="outline"
            color="slate"
            size="sm"
            @click="backToOrders"
          />
          <Button
            v-for="action in primaryActions"
            :key="action.key"
            :label="action.label"
            :icon="action.icon"
            :variant="action.variant"
            :color="action.color"
            size="sm"
            :is-loading="action.loading && isSaving"
            :disabled="isSaving"
            @click="action.run"
          />
        </div>
      </footer>
    </div>

    <template #dialogs>
      <Dialog
        ref="paymentDialogRef"
        :title="t('CATALOG.ORDERS.PAYMENT_DIALOG.TITLE')"
        :description="
          order
            ? t('CATALOG.ORDERS.PAYMENT_DIALOG.DESCRIPTION', {
                balance: money(order.balance_due),
                total: money(order.total),
              })
            : ''
        "
        :confirm-button-label="t('CATALOG.COMMON.SAVE')"
        :is-loading="isSaving"
        :disable-confirm-button="!(Number(payment.amount) > 0)"
        @confirm="registerPayment"
      >
        <div class="flex flex-col gap-4">
          <div class="flex flex-col gap-1">
            <span class="text-label-small text-n-slate-12">
              {{ t('CATALOG.ORDERS.PAYMENT_DIALOG.METHOD') }}
            </span>
            <Select
              v-model="payment.paymentMethod"
              :options="methodOptions"
              class="!w-full [&>select]:w-full"
              :aria-label="t('CATALOG.ORDERS.PAYMENT_DIALOG.METHOD')"
            />
          </div>
          <Input
            v-model="payment.amount"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.ORDERS.PAYMENT_DIALOG.AMOUNT')"
          />
          <template v-if="isCash">
            <Input
              v-model="payment.tenderedAmount"
              type="number"
              min="0"
              step="0.01"
              :label="t('CATALOG.ORDERS.PAYMENT_DIALOG.TENDERED')"
            />
            <span v-if="paymentChange" class="text-body-main text-n-teal-11">
              {{
                t('CATALOG.ORDERS.PAYMENT_DIALOG.CHANGE', {
                  amount: money(paymentChange),
                })
              }}
            </span>
          </template>
          <Input
            v-model="payment.reference"
            :label="t('CATALOG.ORDERS.PAYMENT_DIALOG.REFERENCE')"
            :placeholder="
              t('CATALOG.ORDERS.PAYMENT_DIALOG.REFERENCE_PLACEHOLDER')
            "
          />
          <div class="flex items-center gap-2">
            <Button
              :label="t('CATALOG.ORDERS.PAYMENT_DIALOG.ATTACH_RECEIPT')"
              icon="i-lucide-paperclip"
              variant="faded"
              color="slate"
              size="sm"
              @click="receiptInputRef.click()"
            />
            <span
              v-if="payment.receipt"
              class="truncate text-label-small text-n-slate-11"
            >
              {{ payment.receipt.name }}
            </span>
            <input
              ref="receiptInputRef"
              type="file"
              :accept="ORDER_ATTACHMENT_ACCEPT"
              class="hidden"
              @change="pickReceipt"
            />
          </div>
        </div>
      </Dialog>
      <Dialog
        ref="cancelDialogRef"
        type="alert"
        :title="
          order
            ? t('CATALOG.ORDERS.CANCEL_DIALOG.TITLE', { number: order.number })
            : ''
        "
        :description="t('CATALOG.ORDERS.CANCEL_DIALOG.DESCRIPTION')"
        :confirm-button-label="t('CATALOG.ORDERS.CANCEL_DIALOG.CONFIRM')"
        :cancel-button-label="t('CATALOG.ORDERS.CANCEL_DIALOG.KEEP')"
        :is-loading="isSaving"
        @confirm="cancelOrder"
      >
        <TextArea
          v-model="cancelReason"
          :label="t('CATALOG.ORDERS.CANCEL_DIALOG.REASON')"
          :placeholder="t('CATALOG.ORDERS.CANCEL_DIALOG.REASON_PLACEHOLDER')"
          :max-length="NOTES_MAX_LENGTH"
        />
      </Dialog>
    </template>
  </CatalogPageLayout>
</template>
