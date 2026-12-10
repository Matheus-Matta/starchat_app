<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CatalogCouponsAPI from 'dashboard/api/catalog/coupons';
import CatalogCategoriesAPI from 'dashboard/api/catalog/categories';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import CatalogStatusBadge from 'dashboard/components-next/Catalog/CatalogStatusBadge.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';
import CouponDialog from '../components/CouponDialog.vue';
import { formatPrice, formatDateTime } from '../helpers';

const { t, locale } = useI18n();

const coupons = ref([]);
const categories = ref([]);
const isLoading = ref(true);
const selectedCoupon = ref(null);
const couponDialogRef = ref(null);
const deleteDialogRef = ref(null);

const headers = computed(() => [
  t('CATALOG.COUPONS.TABLE.CODE'),
  t('CATALOG.COUPONS.TABLE.DISCOUNT'),
  t('CATALOG.COUPONS.TABLE.VALIDITY'),
  t('CATALOG.COUPONS.TABLE.USES'),
  t('CATALOG.COUPONS.TABLE.STATUS'),
  '',
]);

const discount = coupon => {
  if (coupon.discount_type === 'free_shipping') {
    return t('CATALOG.COUPONS.DISCOUNT_TYPES.free_shipping');
  }
  return coupon.discount_type === 'percentage'
    ? `${Number(coupon.value)}%`
    : formatPrice(coupon.value);
};

const validity = coupon => {
  const date = value => formatDateTime(value, locale.value);
  if (coupon.starts_at && coupon.ends_at) {
    return t('CATALOG.COUPONS.VALIDITY.BETWEEN', {
      start: date(coupon.starts_at),
      end: date(coupon.ends_at),
    });
  }
  if (coupon.ends_at) {
    return t('CATALOG.COUPONS.VALIDITY.UNTIL', { end: date(coupon.ends_at) });
  }
  if (coupon.starts_at) {
    return t('CATALOG.COUPONS.VALIDITY.FROM', {
      start: date(coupon.starts_at),
    });
  }
  return t('CATALOG.COUPONS.VALIDITY.ALWAYS');
};

const uses = coupon =>
  coupon.usage_limit ? `${coupon.uses} / ${coupon.usage_limit}` : coupon.uses;

const fetchCoupons = async () => {
  try {
    const { data } = await CatalogCouponsAPI.get();
    coupons.value = data.payload;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const confirmDelete = coupon => {
  selectedCoupon.value = coupon;
  deleteDialogRef.value.open();
};

const deleteCoupon = async () => {
  try {
    await CatalogCouponsAPI.delete(selectedCoupon.value.id);
    useAlert(t('CATALOG.COMMON.DELETE_SUCCESS'));
    await fetchCoupons();
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    deleteDialogRef.value.close();
  }
};

onMounted(async () => {
  const { data } = await CatalogCategoriesAPI.get();
  categories.value = data.payload;
  await fetchCoupons();
});
</script>

<template>
  <CatalogPageLayout
    :title="t('CATALOG.COUPONS.TITLE')"
    :description="t('CATALOG.COUPONS.DESCRIPTION')"
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        icon="i-lucide-plus"
        :label="t('CATALOG.COUPONS.NEW')"
        size="sm"
        @click="couponDialogRef.open(null)"
      />
    </template>

    <BaseTable
      :headers="headers"
      :items="coupons"
      :no-data-message="t('CATALOG.COUPONS.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow v-for="coupon in items" :key="coupon.id" :item="coupon">
          <BaseTableCell>
            <div class="flex flex-col">
              <span class="text-n-slate-12">{{ coupon.code }}</span>
              <span class="text-label-small text-n-slate-11">
                {{ coupon.name }}
              </span>
            </div>
          </BaseTableCell>
          <BaseTableCell>{{ discount(coupon) }}</BaseTableCell>
          <BaseTableCell>{{ validity(coupon) }}</BaseTableCell>
          <BaseTableCell>{{ uses(coupon) }}</BaseTableCell>
          <BaseTableCell>
            <CatalogStatusBadge :active="coupon.active" />
          </BaseTableCell>
          <BaseTableCell align="end">
            <div class="flex justify-end gap-1">
              <Button
                icon="i-lucide-pencil"
                variant="ghost"
                color="slate"
                size="sm"
                :aria-label="t('CATALOG.COMMON.EDIT')"
                @click="couponDialogRef.open(coupon)"
              />
              <Button
                icon="i-lucide-trash-2"
                variant="ghost"
                color="ruby"
                size="sm"
                :aria-label="t('CATALOG.COMMON.DELETE')"
                @click="confirmDelete(coupon)"
              />
            </div>
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>

    <template #dialogs>
      <CouponDialog
        ref="couponDialogRef"
        :categories="categories"
        @saved="fetchCoupons"
      />
      <CatalogDeleteDialog
        ref="deleteDialogRef"
        :name="selectedCoupon?.code"
        @confirm="deleteCoupon"
      />
    </template>
  </CatalogPageLayout>
</template>
