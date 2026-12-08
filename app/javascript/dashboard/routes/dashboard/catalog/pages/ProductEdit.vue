<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import CatalogCategoriesAPI from 'dashboard/api/catalog/categories';
import CatalogBrandsAPI from 'dashboard/api/catalog/brands';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import VariantImageInput from '../components/VariantImageInput.vue';
import {
  PRODUCT_KINDS,
  PRODUCT_TYPES,
  SALE_METHODS,
  UNITS,
} from '../constants';
import { formatPrice } from '../helpers';

const props = defineProps({
  productId: { type: String, default: '' },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const DESCRIPTION_MAX_LENGTH = 5000;

// Variation attributes (Color, Size) are named once for the product; each variant
// fills in its own values, keyed by the attribute's local id so renaming keeps them.
let attributeSeq = 0;
const newAttribute = (name = '') => {
  attributeSeq += 1;
  return { id: attributeSeq, name };
};

const newVariant = isDefault => ({
  id: null,
  sku: '',
  name: '',
  optionValues: {},
  price: '',
  promotional_price: '',
  stock_quantity: 0,
  active: true,
  is_default: isDefault,
  _destroy: false,
});

const emptyForm = productType => ({
  name: '',
  reference: '',
  product_type: productType,
  sale_method: 'unit',
  unit: 'UN',
  description: '',
  category_id: '',
  brand_id: '',
  track_stock: productType !== 'service',
  active: true,
  variants: [newVariant(true)],
  kit_components: [],
});

const form = ref(
  emptyForm(route.query.kind === PRODUCT_KINDS.SERVICES ? 'service' : 'simple')
);
const attributes = ref([]);
const images = ref([]);
const suggestions = ref([]);
const categories = ref([]);
const brands = ref([]);
const componentOptions = ref([]);
const isLoading = ref(!!props.productId);
const isSaving = ref(false);
const isDeleting = ref(false);
const deleteDialogRef = ref(null);
const fileInputRef = ref(null);

const isPersisted = computed(() => !!props.productId);
const isService = computed(() => form.value.product_type === 'service');
const isKit = computed(() => form.value.product_type === 'kit');
const visibleVariants = computed(() =>
  form.value.variants.filter(variant => !variant._destroy)
);
const showsVariantTable = computed(
  () =>
    form.value.product_type === 'variable' || visibleVariants.value.length > 1
);
const defaultVariant = computed(() =>
  visibleVariants.value.find(variant => variant.is_default)
);
const pageTitle = computed(() => {
  if (isPersisted.value) return form.value.name;
  return isService.value
    ? t('CATALOG.PRODUCT_FORM.NEW_SERVICE_TITLE')
    : t('CATALOG.PRODUCT_FORM.NEW_TITLE');
});
const listRouteName = computed(() =>
  isService.value ? 'catalog_services_index' : 'catalog_products_index'
);

const typeOptions = computed(() =>
  PRODUCT_TYPES.map(value => ({
    value,
    label: t(`CATALOG.PRODUCT_FORM.TYPES.${value}`),
  }))
);
const saleMethodOptions = computed(() =>
  SALE_METHODS.map(value => ({
    value,
    label: t(`CATALOG.PRODUCT_FORM.SALE_METHODS.${value}`),
  }))
);
const unitOptions = UNITS.map(value => ({ value, label: value }));
const categoryOptions = computed(() => [
  { value: '', label: t('CATALOG.PRODUCT_FORM.NO_CATEGORY') },
  ...categories.value.map(category => ({
    value: category.id,
    label: category.path,
  })),
]);
const brandOptions = computed(() => [
  { value: '', label: t('CATALOG.PRODUCT_FORM.NO_BRAND') },
  ...brands.value.map(brand => ({ value: brand.id, label: brand.name })),
]);

const optionsToValues = options =>
  Object.fromEntries(
    Object.entries(options || {}).map(([name, value]) => [
      attributes.value.find(attribute => attribute.name === name).id,
      value,
    ])
  );

const applyProduct = product => {
  const names = [
    ...new Set(
      product.variants.flatMap(variant => Object.keys(variant.options))
    ),
  ];
  attributes.value = names.map(name => newAttribute(name));
  form.value = {
    name: product.name,
    reference: product.reference || '',
    product_type: product.product_type,
    sale_method: product.sale_method,
    unit: product.unit,
    description: product.description || '',
    category_id: product.category?.id || '',
    brand_id: product.brand?.id || '',
    track_stock: product.track_stock,
    active: product.active,
    variants: product.variants.map(variant => ({
      ...variant,
      name: variant.name || '',
      optionValues: optionsToValues(variant.options),
      promotional_price: variant.promotional_price ?? '',
      stock_quantity: Number(variant.stock_quantity),
      _destroy: false,
    })),
    kit_components: (product.kit_components || []).map(component => ({
      ...component,
      _destroy: false,
    })),
  };
  images.value = product.images;
};

const fetchSuggestions = async () => {
  if (isService.value) return;
  const { data } = await CatalogProductsAPI.suggestions(props.productId);
  suggestions.value = data.payload;
};

const blankToNull = value => (value === '' ? null : value);

const variantOptions = variant =>
  Object.fromEntries(
    attributes.value
      .map(attribute => [
        attribute.name.trim(),
        (variant.optionValues[attribute.id] || '').trim(),
      ])
      .filter(([name, value]) => name && value)
  );

// Without a name of its own, a variant is called by its values ("Blue / M").
const variantName = variant =>
  variant.name.trim() || Object.values(variantOptions(variant)).join(' / ');

const buildPayload = () => ({
  product: {
    name: form.value.name,
    reference: blankToNull(form.value.reference),
    product_type: form.value.product_type,
    sale_method: form.value.sale_method,
    unit: form.value.unit,
    description: form.value.description,
    category_id: blankToNull(form.value.category_id),
    brand_id: blankToNull(form.value.brand_id),
    track_stock: form.value.track_stock,
    active: form.value.active,
    variants_attributes: form.value.variants.map(variant => ({
      id: variant.id,
      sku: variant.sku,
      name: variantName(variant),
      options: variantOptions(variant),
      price: variant.price,
      promotional_price: blankToNull(variant.promotional_price),
      stock_quantity: variant.stock_quantity,
      active: variant.active,
      is_default: variant.is_default,
      _destroy: variant._destroy,
    })),
    kit_components_attributes: form.value.kit_components.map(component => ({
      id: component.id,
      variant_id: component.variant_id,
      quantity: component.quantity,
      _destroy: component._destroy || !isKit.value,
    })),
  },
});

const saveProduct = async () => {
  isSaving.value = true;
  try {
    const { data } = isPersisted.value
      ? await CatalogProductsAPI.update(props.productId, buildPayload())
      : await CatalogProductsAPI.create(buildPayload());
    useAlert(t('CATALOG.COMMON.SAVE_SUCCESS'));
    if (isPersisted.value) {
      applyProduct(data);
      await fetchSuggestions();
    } else {
      router.replace({
        name: 'catalog_product_edit',
        params: { productId: String(data.id) },
      });
    }
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const deleteProduct = async () => {
  isDeleting.value = true;
  try {
    await CatalogProductsAPI.delete(props.productId);
    useAlert(t('CATALOG.COMMON.DELETE_SUCCESS'));
    router.push({ name: listRouteName.value });
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isDeleting.value = false;
    deleteDialogRef.value?.close();
  }
};

const addVariant = () => form.value.variants.push(newVariant(false));

const addAttribute = () => attributes.value.push(newAttribute());

const removeAttribute = attribute => {
  attributes.value = attributes.value.filter(item => item !== attribute);
  form.value.variants.forEach(variant => {
    delete variant.optionValues[attribute.id];
  });
};

const removeVariant = variant => {
  if (variant.id) {
    variant._destroy = true;
  } else {
    form.value.variants.splice(form.value.variants.indexOf(variant), 1);
  }
  if (variant.is_default && visibleVariants.value.length) {
    variant.is_default = false;
    visibleVariants.value[0].is_default = true;
  }
};

const setDefaultVariant = selected => {
  form.value.variants.forEach(variant => {
    variant.is_default = variant === selected;
  });
};

const searchComponents = async query => {
  const { data } = await CatalogProductsAPI.get({
    kind: PRODUCT_KINDS.GOODS,
    q: query || undefined,
  });
  componentOptions.value = data.payload
    .filter(product => !['kit', 'service'].includes(product.product_type))
    .flatMap(product => product.variants)
    .map(variant => ({
      value: variant.id,
      label: `${variant.display_name} (${variant.sku})`,
      sku: variant.sku,
      name: variant.display_name,
    }));
};

const addComponent = variantId => {
  const option = componentOptions.value.find(item => item.value === variantId);
  const existing = form.value.kit_components.find(
    component => component.variant_id === variantId
  );
  if (!option) return;
  if (existing) {
    existing._destroy = false;
    return;
  }
  form.value.kit_components.push({
    id: null,
    variant_id: option.value,
    sku: option.sku,
    name: option.name,
    quantity: 1,
    _destroy: false,
  });
};

const removeComponent = component => {
  if (component.id) {
    component._destroy = true;
  } else {
    form.value.kit_components.splice(
      form.value.kit_components.indexOf(component),
      1
    );
  }
};

const uploadImages = async event => {
  const files = Array.from(event.target.files || []);
  if (!files.length) return;
  try {
    const { data } = await CatalogProductsAPI.attachImages(
      props.productId,
      files
    );
    images.value = data.images;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    event.target.value = '';
  }
};

const deleteImage = async image => {
  try {
    await CatalogProductsAPI.deleteImage(props.productId, image.id);
    images.value = images.value.filter(item => item.id !== image.id);
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  }
};

// Creating a product swaps the route to its edit page while reusing this component.
const load = async () => {
  try {
    const [categoriesResponse, brandsResponse] = await Promise.all([
      CatalogCategoriesAPI.get(),
      CatalogBrandsAPI.get(),
    ]);
    categories.value = categoriesResponse.data.payload;
    brands.value = brandsResponse.data.payload;
    if (isPersisted.value) {
      const { data } = await CatalogProductsAPI.show(props.productId);
      applyProduct(data);
      await fetchSuggestions();
    }
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    isLoading.value = false;
  }
};

watch(() => props.productId, load, { immediate: true });
</script>

<template>
  <CatalogPageLayout :title="pageTitle" :is-loading="isLoading">
    <template #actions>
      <Button
        :label="t('CATALOG.PRODUCT_FORM.BACK')"
        variant="faded"
        color="slate"
        size="sm"
        @click="router.push({ name: listRouteName })"
      />
      <Button
        v-if="isPersisted"
        :label="t('CATALOG.COMMON.DELETE')"
        variant="faded"
        color="ruby"
        size="sm"
        @click="deleteDialogRef.open()"
      />
      <Button
        :label="t('CATALOG.COMMON.SAVE')"
        size="sm"
        :is-loading="isSaving"
        @click="saveProduct"
      />
    </template>

    <div
      class="grid items-start grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_18rem]"
    >
      <div class="flex flex-col min-w-0 gap-6">
        <section
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <h3 class="text-heading-3 text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.SECTIONS.DETAILS') }}
          </h3>
          <Input
            v-model="form.name"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.NAME')"
          />
          <TextArea
            v-model="form.description"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.DESCRIPTION')"
            :max-length="DESCRIPTION_MAX_LENGTH"
            auto-height
          />
        </section>

        <section
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <div class="flex items-center justify-between">
            <h3 class="text-heading-3 text-n-slate-12">
              {{ t('CATALOG.PRODUCT_FORM.SECTIONS.IMAGES') }}
            </h3>
            <Button
              v-if="isPersisted"
              icon="i-lucide-upload"
              :label="t('CATALOG.PRODUCT_FORM.UPLOAD_IMAGES')"
              variant="faded"
              size="sm"
              @click="fileInputRef.click()"
            />
            <input
              ref="fileInputRef"
              type="file"
              accept="image/jpeg,image/png,image/webp"
              multiple
              class="hidden"
              @change="uploadImages"
            />
          </div>
          <p v-if="!isPersisted" class="text-body-main text-n-slate-11">
            {{ t('CATALOG.PRODUCT_FORM.IMAGES_AFTER_SAVE') }}
          </p>
          <p v-else-if="!images.length" class="text-body-main text-n-slate-11">
            {{ t('CATALOG.PRODUCT_FORM.IMAGES_EMPTY') }}
          </p>
          <div v-else class="flex flex-wrap gap-3">
            <div
              v-for="(image, index) in images"
              :key="image.id"
              class="relative group"
            >
              <img
                :src="image.thumb_url"
                :alt="form.name"
                class="object-cover border rounded-lg size-28 border-n-weak"
              />
              <span
                v-if="index === 0"
                class="absolute px-1.5 rounded-md bottom-1 start-1 text-label-small bg-n-solid-1/90 text-n-slate-12"
              >
                {{ t('CATALOG.PRODUCT_FORM.MAIN_IMAGE') }}
              </span>
              <Button
                icon="i-lucide-trash-2"
                color="ruby"
                size="xs"
                class="absolute hidden top-1 end-1 group-hover:flex"
                :aria-label="t('CATALOG.PRODUCT_FORM.DELETE_IMAGE')"
                @click="deleteImage(image)"
              />
            </div>
          </div>
        </section>

        <section
          v-if="!showsVariantTable"
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <h3 class="text-heading-3 text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.SECTIONS.PRICING') }}
          </h3>
          <div
            v-if="defaultVariant"
            class="grid grid-cols-2 gap-4 sm:grid-cols-4"
          >
            <Input
              v-model="defaultVariant.sku"
              :label="t('CATALOG.PRODUCT_FORM.FIELDS.SKU')"
            />
            <Input
              v-model="defaultVariant.price"
              type="number"
              min="0"
              :label="t('CATALOG.PRODUCT_FORM.FIELDS.PRICE')"
            />
            <Input
              v-model="defaultVariant.promotional_price"
              type="number"
              min="0"
              :label="t('CATALOG.PRODUCT_FORM.FIELDS.PROMOTIONAL_PRICE')"
            />
            <Input
              v-if="form.track_stock && !isService && !isKit"
              v-model="defaultVariant.stock_quantity"
              type="number"
              :label="t('CATALOG.PRODUCT_FORM.FIELDS.STOCK')"
            />
          </div>
        </section>

        <section
          v-else
          class="flex flex-col gap-5 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <div class="flex flex-col gap-1">
            <h3 class="text-heading-3 text-n-slate-12">
              {{ t('CATALOG.PRODUCT_FORM.SECTIONS.VARIANTS') }}
            </h3>
            <p class="text-body-main text-n-slate-11">
              {{ t('CATALOG.PRODUCT_FORM.VARIANTS_DESCRIPTION') }}
            </p>
          </div>

          <div class="flex flex-col gap-2">
            <span class="text-label-small text-n-slate-12">
              {{ t('CATALOG.PRODUCT_FORM.ATTRIBUTES') }}
            </span>
            <div class="flex flex-wrap items-center gap-2">
              <div
                v-for="attribute in attributes"
                :key="attribute.id"
                class="flex items-center gap-1"
              >
                <Input
                  v-model="attribute.name"
                  size="sm"
                  :placeholder="
                    t('CATALOG.PRODUCT_FORM.ATTRIBUTE_NAME_PLACEHOLDER')
                  "
                />
                <Button
                  icon="i-lucide-x"
                  variant="ghost"
                  color="slate"
                  size="xs"
                  :aria-label="t('CATALOG.PRODUCT_FORM.REMOVE_ATTRIBUTE')"
                  @click="removeAttribute(attribute)"
                />
              </div>
              <Button
                icon="i-lucide-plus"
                :label="t('CATALOG.PRODUCT_FORM.ADD_ATTRIBUTE')"
                variant="link"
                size="sm"
                @click="addAttribute"
              />
            </div>
          </div>

          <div
            v-for="(variant, index) in visibleVariants"
            :key="variant.id || `new-${index}`"
            class="flex flex-col gap-3 p-4 border rounded-lg border-n-weak"
          >
            <div class="flex items-center justify-between gap-3">
              <div class="flex items-center min-w-0 gap-3">
                <VariantImageInput
                  v-if="variant.id"
                  v-model="variant.image_url"
                  :product-id="productId"
                  :variant-id="variant.id"
                />
                <span class="truncate text-heading-3 text-n-slate-12">
                  {{
                    variantName(variant) ||
                    t('CATALOG.PRODUCT_FORM.VARIANT_NUMBER', {
                      number: index + 1,
                    })
                  }}
                </span>
              </div>
              <div class="flex items-center gap-3 shrink-0">
                <label
                  class="flex items-center gap-1 text-label-small text-n-slate-11"
                >
                  <input
                    type="radio"
                    :checked="variant.is_default"
                    @change="setDefaultVariant(variant)"
                  />
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.DEFAULT') }}
                </label>
                <label
                  class="flex items-center gap-1 text-label-small text-n-slate-11"
                >
                  <Switch v-model="variant.active" />
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.ACTIVE') }}
                </label>
                <Button
                  icon="i-lucide-trash-2"
                  variant="ghost"
                  color="ruby"
                  size="sm"
                  :disabled="visibleVariants.length === 1"
                  :aria-label="t('CATALOG.PRODUCT_FORM.REMOVE_VARIANT')"
                  @click="removeVariant(variant)"
                />
              </div>
            </div>
            <div
              v-if="attributes.length"
              class="grid grid-cols-2 gap-3 sm:grid-cols-3"
            >
              <Input
                v-for="attribute in attributes"
                :key="attribute.id"
                v-model="variant.optionValues[attribute.id]"
                :label="
                  attribute.name ||
                  t('CATALOG.PRODUCT_FORM.ATTRIBUTE_NAME_PLACEHOLDER')
                "
              />
            </div>
            <div class="grid grid-cols-2 gap-3 sm:grid-cols-5">
              <Input
                v-model="variant.name"
                :label="t('CATALOG.PRODUCT_FORM.FIELDS.VARIANT_NAME')"
                :placeholder="variantName({ ...variant, name: '' })"
              />
              <Input
                v-model="variant.sku"
                :label="t('CATALOG.PRODUCT_FORM.FIELDS.SKU')"
              />
              <Input
                v-model="variant.price"
                type="number"
                min="0"
                :label="t('CATALOG.PRODUCT_FORM.FIELDS.PRICE')"
              />
              <Input
                v-model="variant.promotional_price"
                type="number"
                min="0"
                :label="t('CATALOG.PRODUCT_FORM.FIELDS.PROMOTIONAL_PRICE')"
              />
              <Input
                v-if="form.track_stock"
                v-model="variant.stock_quantity"
                type="number"
                :label="t('CATALOG.PRODUCT_FORM.FIELDS.STOCK')"
              />
            </div>
          </div>
          <Button
            icon="i-lucide-plus"
            :label="t('CATALOG.PRODUCT_FORM.ADD_VARIANT')"
            variant="faded"
            size="sm"
            class="self-start"
            @click="addVariant"
          />
        </section>

        <section
          v-if="isKit"
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <h3 class="text-heading-3 text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.SECTIONS.KIT') }}
          </h3>
          <ComboBox
            model-value=""
            :options="componentOptions"
            :placeholder="t('CATALOG.PRODUCT_FORM.COMPONENT_SEARCH')"
            :search-placeholder="t('CATALOG.PRODUCT_FORM.COMPONENT_SEARCH')"
            :empty-state="t('CATALOG.PRODUCT_FORM.COMPONENT_EMPTY')"
            use-api-results
            @open="searchComponents('')"
            @search="searchComponents"
            @update:model-value="addComponent"
          />
          <p
            v-if="!form.kit_components.some(component => !component._destroy)"
            class="text-body-main text-n-slate-11"
          >
            {{ t('CATALOG.PRODUCT_FORM.COMPONENTS_EMPTY') }}
          </p>
          <template v-for="component in form.kit_components">
            <div
              v-if="!component._destroy"
              :key="component.variant_id"
              class="flex items-end gap-3"
            >
              <span class="flex-1 pb-2 text-body-main text-n-slate-12">
                {{ component.name }}
                <span class="text-n-slate-10">({{ component.sku }})</span>
              </span>
              <Input
                v-model="component.quantity"
                type="number"
                min="0"
                :label="t('CATALOG.PRODUCT_FORM.FIELDS.QUANTITY')"
              />
              <Button
                icon="i-lucide-trash-2"
                variant="ghost"
                color="ruby"
                size="sm"
                :aria-label="t('CATALOG.PRODUCT_FORM.REMOVE_COMPONENT')"
                @click="removeComponent(component)"
              />
            </div>
          </template>
        </section>

        <section
          v-if="isPersisted && !isService"
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <div class="flex items-center justify-between">
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-3 text-n-slate-12">
                {{ t('CATALOG.PRODUCT_FORM.SECTIONS.SUGGESTIONS') }}
              </h3>
              <p class="text-body-main text-n-slate-11">
                {{ t('CATALOG.PRODUCT_FORM.SUGGESTIONS_DESCRIPTION') }}
              </p>
            </div>
            <Button
              :label="t('CATALOG.PRODUCT_FORM.MANAGE_RULES')"
              variant="link"
              size="sm"
              @click="router.push({ name: 'catalog_rules_index' })"
            />
          </div>
          <p v-if="!suggestions.length" class="text-body-main text-n-slate-11">
            {{ t('CATALOG.PRODUCT_FORM.SUGGESTIONS_EMPTY') }}
          </p>
          <ul v-else class="flex flex-col !m-0 divide-y divide-n-weak">
            <li
              v-for="suggestion in suggestions"
              :key="suggestion.product_id"
              class="flex items-center justify-between gap-3 py-2"
            >
              <span
                class="flex items-center gap-2 text-body-main text-n-slate-12"
              >
                <span
                  class="px-2 py-0.5 rounded-md text-label-small bg-n-alpha-2 text-n-slate-11"
                >
                  {{ t(`CATALOG.RULE_KINDS.${suggestion.kind}`) }}
                </span>
                {{ suggestion.name }}
              </span>
              <span class="text-body-main text-n-slate-12">
                {{ formatPrice(suggestion.price) }}
              </span>
            </li>
          </ul>
        </section>
      </div>

      <aside class="flex flex-col gap-6 lg:sticky lg:top-0">
        <section
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <h3 class="text-heading-3 text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.SECTIONS.STATUS') }}
          </h3>
          <label class="flex items-center gap-2 text-body-main text-n-slate-12">
            <Switch v-model="form.active" />
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.ACTIVE') }}
          </label>
        </section>

        <section
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <h3 class="text-heading-3 text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.SECTIONS.ORGANIZATION') }}
          </h3>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.TYPE') }}
            <Select v-model="form.product_type" :options="typeOptions" />
          </label>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.CATEGORY') }}
            <Select v-model="form.category_id" :options="categoryOptions" />
          </label>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.BRAND') }}
            <Select v-model="form.brand_id" :options="brandOptions" />
          </label>
          <Input
            v-model="form.reference"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.REFERENCE')"
          />
        </section>

        <section
          class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
        >
          <h3 class="text-heading-3 text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.SECTIONS.INVENTORY') }}
          </h3>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.UNIT') }}
            <Select v-model="form.unit" :options="unitOptions" />
          </label>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.SALE_METHOD') }}
            <Select v-model="form.sale_method" :options="saleMethodOptions" />
          </label>
          <label
            v-if="!isService"
            class="flex items-center gap-2 text-body-main text-n-slate-12"
          >
            <Switch v-model="form.track_stock" />
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.TRACK_STOCK') }}
          </label>
        </section>
      </aside>
    </div>

    <CatalogDeleteDialog
      ref="deleteDialogRef"
      :name="form.name"
      :is-loading="isDeleting"
      @confirm="deleteProduct"
    />
  </CatalogPageLayout>
</template>
