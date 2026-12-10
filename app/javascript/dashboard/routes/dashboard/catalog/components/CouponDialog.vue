<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogCouponsAPI from 'dashboard/api/catalog/coupons';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import ProductChipsInput from './ProductChipsInput.vue';
import { toDateTimeInput, fromDateTimeInput } from '../helpers';
import {
  COUPON_DISCOUNT_TYPES,
  COUPON_PRODUCT_SCOPES,
  WEEKDAYS,
} from '../constants';

defineProps({
  categories: { type: Array, required: true },
});

const emit = defineEmits(['saved']);
const { t } = useI18n();

const LIMIT_FIELDS = [
  'usage_limit',
  'usage_limit_per_customer',
  'min_subtotal',
  'max_subtotal',
  'min_quantity',
  'max_quantity',
  'min_item_price',
  'max_item_price',
];

const emptyForm = () => ({
  id: null,
  code: '',
  name: '',
  description: '',
  discount_type: 'percentage',
  value: '',
  active: true,
  starts_at: '',
  ends_at: '',
  weekdays: [],
  start_time: '',
  end_time: '',
  ...Object.fromEntries(LIMIT_FIELDS.map(field => [field, ''])),
  product_scope: 'all',
  products: [],
  excluded_products: [],
  category_ids: [],
  excluded_category_ids: [],
  first_order_only: false,
  exclude_promotional: false,
});

const form = ref(emptyForm());
const isSaving = ref(false);
const dialogRef = ref(null);

const isFreeShipping = computed(
  () => form.value.discount_type === 'free_shipping'
);
const discountTypeOptions = computed(() =>
  COUPON_DISCOUNT_TYPES.map(value => ({
    value,
    label: t(`CATALOG.COUPONS.DISCOUNT_TYPES.${value}`),
  }))
);
const scopeOptions = computed(() =>
  COUPON_PRODUCT_SCOPES.map(value => ({
    value,
    label: t(`CATALOG.COUPONS.SCOPES.${value}`),
  }))
);
const canSave = computed(() => {
  const { code, name, value, product_scope, products, category_ids } =
    form.value;
  if (!code.trim() || !name.trim()) return false;
  if (!isFreeShipping.value && !Number(value)) return false;
  if (product_scope === 'products') return products.length > 0;
  if (product_scope === 'categories') return category_ids.length > 0;
  return true;
});

const toggleWeekday = day => {
  const { weekdays } = form.value;
  form.value.weekdays = weekdays.includes(day)
    ? weekdays.filter(item => item !== day)
    : [...weekdays, day].sort();
};

const blankToNull = value => (value === '' || value === null ? null : value);

const save = async () => {
  isSaving.value = true;
  const { product_scope: scope } = form.value;
  const payload = {
    coupon: {
      code: form.value.code,
      name: form.value.name,
      description: form.value.description,
      discount_type: form.value.discount_type,
      value: isFreeShipping.value ? 0 : form.value.value,
      active: form.value.active,
      starts_at: fromDateTimeInput(form.value.starts_at),
      ends_at: fromDateTimeInput(form.value.ends_at),
      weekdays: form.value.weekdays,
      start_time: form.value.start_time,
      end_time: form.value.end_time,
      ...Object.fromEntries(
        LIMIT_FIELDS.map(field => [field, blankToNull(form.value[field])])
      ),
      product_scope: scope,
      product_ids:
        scope === 'products' ? form.value.products.map(({ id }) => id) : [],
      category_ids: scope === 'categories' ? form.value.category_ids : [],
      excluded_product_ids: form.value.excluded_products.map(({ id }) => id),
      excluded_category_ids: form.value.excluded_category_ids,
      first_order_only: form.value.first_order_only,
      exclude_promotional: form.value.exclude_promotional,
    },
  };
  try {
    if (form.value.id) {
      await CatalogCouponsAPI.update(form.value.id, payload);
    } else {
      await CatalogCouponsAPI.create(payload);
    }
    useAlert(t('CATALOG.COMMON.SAVE_SUCCESS'));
    dialogRef.value.close();
    emit('saved');
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

defineExpose({
  open: coupon => {
    form.value = coupon
      ? {
          ...emptyForm(),
          ...coupon,
          description: coupon.description || '',
          value: coupon.discount_type === 'free_shipping' ? '' : coupon.value,
          products: [...coupon.products],
          excluded_products: [...coupon.excluded_products],
          starts_at: toDateTimeInput(coupon.starts_at),
          ends_at: toDateTimeInput(coupon.ends_at),
          start_time: coupon.start_time || '',
          end_time: coupon.end_time || '',
          ...Object.fromEntries(
            LIMIT_FIELDS.map(field => [field, coupon[field] ?? ''])
          ),
        }
      : emptyForm();
    dialogRef.value.open();
  },
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="
      form.id
        ? t('CATALOG.COUPONS.FORM.EDIT_TITLE')
        : t('CATALOG.COUPONS.FORM.CREATE_TITLE')
    "
    :confirm-button-label="t('CATALOG.COMMON.SAVE')"
    :is-loading="isSaving"
    :disable-confirm-button="!canSave"
    width="2xl"
    overflow-y-auto
    @confirm="save"
  >
    <div class="flex flex-col gap-6">
      <section class="flex flex-col gap-4">
        <div class="grid grid-cols-2 gap-4">
          <Input
            v-model="form.code"
            :label="t('CATALOG.COUPONS.FORM.CODE')"
            :message="t('CATALOG.COUPONS.FORM.CODE_HINT')"
            placeholder="PROMO10"
          />
          <Input v-model="form.name" :label="t('CATALOG.COUPONS.FORM.NAME')" />
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.COUPONS.FORM.DISCOUNT_TYPE') }}
            <Select
              v-model="form.discount_type"
              :options="discountTypeOptions"
            />
          </label>
          <Input
            v-if="!isFreeShipping"
            v-model="form.value"
            type="number"
            min="0"
            step="0.01"
            :label="
              form.discount_type === 'percentage'
                ? t('CATALOG.COUPONS.FORM.PERCENTAGE')
                : t('CATALOG.COUPONS.FORM.AMOUNT')
            "
          />
        </div>
        <Input
          v-model="form.description"
          :label="t('CATALOG.COUPONS.FORM.DESCRIPTION')"
        />
        <label class="flex items-center gap-2 text-body-main text-n-slate-12">
          <Switch v-model="form.active" />
          {{ t('CATALOG.COUPONS.FORM.ACTIVE') }}
        </label>
      </section>

      <section class="flex flex-col gap-4">
        <span class="text-heading-3 text-n-slate-12">
          {{ t('CATALOG.COUPONS.FORM.VALIDITY') }}
        </span>
        <div class="grid grid-cols-2 gap-4">
          <Input
            v-model="form.starts_at"
            type="datetime-local"
            :label="t('CATALOG.COUPONS.FORM.STARTS_AT')"
          />
          <Input
            v-model="form.ends_at"
            type="datetime-local"
            :label="t('CATALOG.COUPONS.FORM.ENDS_AT')"
          />
        </div>
        <div class="flex flex-col gap-2">
          <span class="text-label-small text-n-slate-12">
            {{ t('CATALOG.COUPONS.FORM.WEEKDAYS') }}
          </span>
          <div class="flex flex-wrap gap-1.5">
            <button
              v-for="day in WEEKDAYS"
              :key="day"
              type="button"
              class="px-2.5 py-1 rounded-lg text-label-small outline outline-1 -outline-offset-1"
              :class="
                form.weekdays.includes(day)
                  ? 'outline-n-brand bg-n-brand/5 text-n-slate-12'
                  : 'outline-n-weak text-n-slate-11 hover:bg-n-alpha-1'
              "
              :aria-pressed="form.weekdays.includes(day)"
              @click="toggleWeekday(day)"
            >
              {{ t(`CATALOG.COUPONS.WEEKDAYS.${day}`) }}
            </button>
          </div>
          <span class="text-label-small text-n-slate-11">
            {{ t('CATALOG.COUPONS.FORM.WEEKDAYS_HINT') }}
          </span>
        </div>
        <div class="grid grid-cols-2 gap-4">
          <Input
            v-model="form.start_time"
            type="time"
            :label="t('CATALOG.COUPONS.FORM.START_TIME')"
          />
          <Input
            v-model="form.end_time"
            type="time"
            :label="t('CATALOG.COUPONS.FORM.END_TIME')"
            :message="t('CATALOG.COUPONS.FORM.TIME_HINT')"
          />
        </div>
      </section>

      <section class="flex flex-col gap-4">
        <span class="text-heading-3 text-n-slate-12">
          {{ t('CATALOG.COUPONS.FORM.LIMITS') }}
        </span>
        <div class="grid grid-cols-2 gap-4">
          <Input
            v-model="form.usage_limit"
            type="number"
            min="1"
            :label="t('CATALOG.COUPONS.FORM.USAGE_LIMIT')"
            :message="t('CATALOG.COUPONS.FORM.EMPTY_NO_LIMIT')"
          />
          <Input
            v-model="form.usage_limit_per_customer"
            type="number"
            min="1"
            :label="t('CATALOG.COUPONS.FORM.USAGE_LIMIT_PER_CUSTOMER')"
          />
          <Input
            v-model="form.min_subtotal"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.COUPONS.FORM.MIN_SUBTOTAL')"
          />
          <Input
            v-model="form.max_subtotal"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.COUPONS.FORM.MAX_SUBTOTAL')"
          />
          <Input
            v-model="form.min_quantity"
            type="number"
            min="0"
            :label="t('CATALOG.COUPONS.FORM.MIN_QUANTITY')"
          />
          <Input
            v-model="form.max_quantity"
            type="number"
            min="0"
            :label="t('CATALOG.COUPONS.FORM.MAX_QUANTITY')"
          />
        </div>
        <label class="flex items-center gap-2 text-body-main text-n-slate-12">
          <Switch v-model="form.first_order_only" />
          {{ t('CATALOG.COUPONS.FORM.FIRST_ORDER_ONLY') }}
        </label>
      </section>

      <section class="flex flex-col gap-4">
        <span class="text-heading-3 text-n-slate-12">
          {{ t('CATALOG.COUPONS.FORM.PRODUCTS') }}
        </span>
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.COUPONS.FORM.SCOPE') }}
          <Select v-model="form.product_scope" :options="scopeOptions" />
        </label>
        <ProductChipsInput
          v-if="form.product_scope === 'products'"
          v-model="form.products"
          :label="t('CATALOG.COUPONS.FORM.INCLUDED_PRODUCTS')"
        />
        <label
          v-if="form.product_scope === 'categories'"
          class="flex flex-col gap-1 text-label-small text-n-slate-12"
        >
          {{ t('CATALOG.COUPONS.FORM.INCLUDED_CATEGORIES') }}
          <ComboBox
            v-model="form.category_ids"
            :options="
              categories.map(category => ({
                value: category.id,
                label: category.path,
              }))
            "
            :placeholder="t('CATALOG.RULES.FORM.SELECT_CATEGORIES')"
            multiple
          />
        </label>
        <ProductChipsInput
          v-model="form.excluded_products"
          :label="t('CATALOG.COUPONS.FORM.EXCLUDED_PRODUCTS')"
        />
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.COUPONS.FORM.EXCLUDED_CATEGORIES') }}
          <ComboBox
            v-model="form.excluded_category_ids"
            :options="
              categories.map(category => ({
                value: category.id,
                label: category.path,
              }))
            "
            :placeholder="t('CATALOG.RULES.FORM.SELECT_CATEGORIES')"
            multiple
          />
        </label>
        <div class="grid grid-cols-2 gap-4">
          <Input
            v-model="form.min_item_price"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.COUPONS.FORM.MIN_ITEM_PRICE')"
          />
          <Input
            v-model="form.max_item_price"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.COUPONS.FORM.MAX_ITEM_PRICE')"
          />
        </div>
        <label class="flex items-center gap-2 text-body-main text-n-slate-12">
          <Switch v-model="form.exclude_promotional" />
          {{ t('CATALOG.COUPONS.FORM.EXCLUDE_PROMOTIONAL') }}
        </label>
      </section>
    </div>
  </Dialog>
</template>
