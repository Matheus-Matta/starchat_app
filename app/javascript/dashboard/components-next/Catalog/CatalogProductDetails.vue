<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  formatCurrency,
  formatPrice,
} from 'dashboard/routes/dashboard/catalog/helpers';

// Everything registered for a product, so the agent can answer the customer without
// leaving the conversation, and the services the rules offer with it (those go into the
// cart through the cart suggestions, which price them by the rule).
const emit = defineEmits(['add', 'send']);

const { t, locale } = useI18n();

const dialogRef = ref(null);
const product = ref(null);
const selectedVariantId = ref(null);
const selectedImageUrl = ref(null);
const suggestions = ref([]);

const variants = computed(() =>
  (product.value?.variants || []).filter(variant => variant.active)
);
const selectedVariant = computed(() =>
  variants.value.find(variant => variant.id === selectedVariantId.value)
);
const gallery = computed(() => [
  ...new Set(
    [
      selectedVariant.value?.image_url,
      ...(product.value?.images || []).map(image => image.thumb_url),
    ].filter(Boolean)
  ),
]);
const mainImageUrl = computed(() => selectedImageUrl.value || gallery.value[0]);
// null means the stock isn't limited, as for services.
const stockLabel = variant =>
  variant.available_quantity === null
    ? t('CATALOG.PRODUCT_DETAILS.UNLIMITED_STOCK')
    : `${Number(variant.available_quantity)} ${product.value.unit}`;
const isOutOfStock = variant =>
  variant.available_quantity !== null &&
  Number(variant.available_quantity) <= 0;
const optionsText = variant =>
  Object.entries(variant.options || {})
    .map(([name, value]) => `${name}: ${value}`)
    .join(' · ');

const details = computed(() =>
  [
    [t('CATALOG.PRODUCT_FORM.FIELDS.CATEGORY'), product.value.category?.path],
    [t('CATALOG.PRODUCT_FORM.FIELDS.BRAND'), product.value.brand?.name],
    [t('CATALOG.PRODUCT_FORM.FIELDS.REFERENCE'), product.value.reference],
    [
      t('CATALOG.PRODUCT_FORM.FIELDS.TYPE'),
      t(`CATALOG.PRODUCT_FORM.TYPES.${product.value.product_type}`),
    ],
    [
      t('CATALOG.PRODUCT_FORM.FIELDS.SALE_METHOD'),
      `${t(`CATALOG.PRODUCT_FORM.SALE_METHODS.${product.value.sale_method}`)} (${product.value.unit})`,
    ],
  ].filter(([, value]) => value)
);

const selectVariant = variant => {
  selectedVariantId.value = variant.id;
  selectedImageUrl.value = null;
};

const open = async selected => {
  product.value = selected;
  const defaultVariant =
    variants.value.find(variant => variant.is_default) || variants.value[0];
  selectVariant(defaultVariant);
  suggestions.value = [];
  dialogRef.value.open();
  const { data } = await CatalogProductsAPI.suggestions(selected.id);
  suggestions.value = data.payload.filter(
    suggestion => suggestion.variant.active
  );
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="3xl"
    overflow-y-auto
    :show-cancel-button="false"
    :show-confirm-button="false"
  >
    <div v-if="product" class="flex flex-col gap-6">
      <div class="grid grid-cols-1 gap-6 sm:grid-cols-2">
        <div class="flex flex-col gap-2">
          <div
            class="flex items-center justify-center overflow-hidden border aspect-square rounded-xl border-n-weak bg-n-solid-1"
          >
            <img
              v-if="mainImageUrl"
              :src="mainImageUrl"
              :alt="product.name"
              class="object-contain size-full"
            />
            <span v-else class="text-5xl i-lucide-package text-n-slate-9" />
          </div>
          <div v-if="gallery.length > 1" class="flex flex-wrap gap-2">
            <button
              v-for="url in gallery"
              :key="url"
              type="button"
              class="overflow-hidden border rounded-lg size-14"
              :class="url === mainImageUrl ? 'border-n-brand' : 'border-n-weak'"
              @click="selectedImageUrl = url"
            >
              <img
                :src="url"
                :alt="product.name"
                class="object-cover size-full"
              />
            </button>
          </div>
        </div>

        <div class="flex flex-col min-w-0 gap-4">
          <div class="flex flex-col gap-1">
            <h3 class="!m-0 text-heading-2 text-n-slate-12">
              {{ product.name }}
            </h3>
            <span
              v-if="selectedVariant"
              class="text-label-small text-n-slate-11"
            >
              {{ t('CATALOG.PRODUCT_FORM.FIELDS.SKU') }}:
              {{ selectedVariant.sku }}
            </span>
          </div>

          <div v-if="selectedVariant" class="flex items-baseline gap-2">
            <span class="text-heading-1 text-n-brand">
              {{
                formatCurrency(
                  selectedVariant.promotional_price || selectedVariant.price,
                  locale
                )
              }}
            </span>
            <s
              v-if="selectedVariant.promotional_price"
              class="text-body-main text-n-slate-10"
            >
              {{ formatCurrency(selectedVariant.price, locale) }}
            </s>
          </div>

          <div v-if="variants.length > 1" class="flex flex-col gap-2">
            <span class="text-label-small text-n-slate-11">
              {{ t('CATALOG.PRODUCT_FORM.SECTIONS.VARIANTS') }}
            </span>
            <div class="flex flex-wrap gap-2">
              <button
                v-for="variant in variants"
                :key="variant.id"
                type="button"
                class="px-3 py-1.5 border rounded-lg text-body-main"
                :class="[
                  variant.id === selectedVariantId
                    ? 'border-n-brand text-n-slate-12 bg-n-alpha-2'
                    : 'border-n-weak text-n-slate-11 hover:text-n-slate-12',
                  isOutOfStock(variant) ? 'line-through' : '',
                ]"
                @click="selectVariant(variant)"
              >
                {{ variant.name || variant.sku }}
              </button>
            </div>
          </div>

          <dl
            v-if="selectedVariant"
            class="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1.5 !m-0 text-body-main"
          >
            <template v-if="optionsText(selectedVariant)">
              <dt class="text-n-slate-11">
                {{ t('CATALOG.PRODUCT_DETAILS.OPTIONS') }}
              </dt>
              <dd class="!m-0 text-n-slate-12">
                {{ optionsText(selectedVariant) }}
              </dd>
            </template>
            <dt class="text-n-slate-11">
              {{ t('CATALOG.PRODUCT_FORM.FIELDS.STOCK') }}
            </dt>
            <dd
              class="!m-0"
              :class="
                isOutOfStock(selectedVariant)
                  ? 'text-n-ruby-11'
                  : 'text-n-slate-12'
              "
            >
              {{ stockLabel(selectedVariant) }}
            </dd>
            <template v-for="[label, value] in details" :key="label">
              <dt class="text-n-slate-11">{{ label }}</dt>
              <dd class="!m-0 text-n-slate-12">{{ value }}</dd>
            </template>
          </dl>

          <div v-if="selectedVariant" class="flex gap-2 mt-auto">
            <Button
              type="button"
              icon="i-lucide-send"
              :label="t('CATALOG.CART.SEND_PRODUCT')"
              size="sm"
              class="flex-1 justify-center"
              @click="emit('send', selectedVariant)"
            />
            <Button
              type="button"
              icon="i-lucide-shopping-cart"
              :label="t('CATALOG.CART.ADD')"
              variant="outline"
              size="sm"
              class="flex-1 justify-center"
              @click="emit('add', selectedVariant)"
            />
          </div>
        </div>
      </div>

      <section v-if="product.description" class="flex flex-col gap-1">
        <h4 class="!m-0 text-heading-3 text-n-slate-12">
          {{ t('CATALOG.PRODUCT_FORM.FIELDS.DESCRIPTION') }}
        </h4>
        <p class="!m-0 whitespace-pre-line text-body-main text-n-slate-11">
          {{ product.description }}
        </p>
      </section>

      <section v-if="variants.length > 1" class="flex flex-col gap-2">
        <h4 class="!m-0 text-heading-3 text-n-slate-12">
          {{ t('CATALOG.PRODUCT_DETAILS.ALL_VARIANTS') }}
        </h4>
        <table class="w-full text-body-main">
          <thead>
            <tr class="text-start text-label-small text-n-slate-11">
              <th class="py-1 font-normal text-start">
                {{ t('CATALOG.PRODUCT_FORM.FIELDS.VARIANT_NAME') }}
              </th>
              <th class="py-1 font-normal text-start">
                {{ t('CATALOG.PRODUCT_FORM.FIELDS.SKU') }}
              </th>
              <th class="py-1 font-normal text-end">
                {{ t('CATALOG.PRODUCT_FORM.FIELDS.PRICE') }}
              </th>
              <th class="py-1 font-normal text-end">
                {{ t('CATALOG.PRODUCT_FORM.FIELDS.STOCK') }}
              </th>
            </tr>
          </thead>
          <tbody class="divide-y divide-n-weak">
            <tr
              v-for="variant in variants"
              :key="variant.id"
              class="cursor-pointer text-n-slate-12 hover:bg-n-alpha-1"
              @click="selectVariant(variant)"
            >
              <td class="py-1.5">{{ variant.name || variant.sku }}</td>
              <td class="py-1.5 text-n-slate-11">{{ variant.sku }}</td>
              <td class="py-1.5 text-end">
                {{ formatPrice(variant.promotional_price || variant.price) }}
              </td>
              <td
                class="py-1.5 text-end"
                :class="isOutOfStock(variant) ? 'text-n-ruby-11' : ''"
              >
                {{ stockLabel(variant) }}
              </td>
            </tr>
          </tbody>
        </table>
      </section>

      <section v-if="suggestions.length" class="flex flex-col gap-2">
        <h4 class="!m-0 text-heading-3 text-n-slate-12">
          {{ t('CATALOG.PRODUCT_FORM.SECTIONS.SUGGESTIONS') }}
        </h4>
        <ul class="flex flex-col !m-0 divide-y divide-n-weak">
          <li
            v-for="suggestion in suggestions"
            :key="suggestion.variant.id"
            class="flex items-center justify-between gap-3 py-2"
          >
            <span
              class="flex items-center min-w-0 gap-2 text-body-main text-n-slate-12"
            >
              <span
                class="px-2 py-0.5 rounded-md text-label-small bg-n-alpha-2 text-n-slate-11 shrink-0"
              >
                {{ t(`CATALOG.RULE_KINDS.${suggestion.kind}`) }}
              </span>
              <span class="truncate">{{ suggestion.name }}</span>
            </span>
            <span class="text-body-main text-n-slate-12 shrink-0">
              {{ formatCurrency(suggestion.price, locale) }}
            </span>
          </li>
        </ul>
      </section>
    </div>
  </Dialog>
</template>
