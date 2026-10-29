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
import { formatOptions, formatPrice, parseOptions } from '../helpers';

const props = defineProps({
  productId: { type: String, default: '' },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const DESCRIPTION_MAX_LENGTH = 5000;

const newVariant = isDefault => ({
  id: null,
  sku: '',
  name: '',
  optionsText: '',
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

const applyProduct = product => {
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
      optionsText: formatOptions(variant.options),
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
      name: variant.name,
      options: parseOptions(variant.optionsText),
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

    <div class="flex flex-col gap-8">
      <section class="flex flex-col gap-4">
        <h3 class="text-heading-2 text-n-slate-12">
          {{ t('CATALOG.PRODUCT_FORM.SECTIONS.DETAILS') }}
        </h3>
        <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Input
            v-model="form.name"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.NAME')"
          />
          <Input
            v-model="form.reference"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.REFERENCE')"
          />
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
          <div class="flex gap-4">
            <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
              {{ t('CATALOG.PRODUCT_FORM.FIELDS.UNIT') }}
              <Select v-model="form.unit" :options="unitOptions" />
            </label>
            <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
              {{ t('CATALOG.PRODUCT_FORM.FIELDS.SALE_METHOD') }}
              <Select v-model="form.sale_method" :options="saleMethodOptions" />
            </label>
          </div>
        </div>
        <TextArea
          v-model="form.description"
          :label="t('CATALOG.PRODUCT_FORM.FIELDS.DESCRIPTION')"
          :max-length="DESCRIPTION_MAX_LENGTH"
          auto-height
        />
        <div class="flex flex-wrap gap-6">
          <label
            v-if="!isService"
            class="flex items-center gap-2 text-body-main text-n-slate-12"
          >
            <Switch v-model="form.track_stock" />
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.TRACK_STOCK') }}
          </label>
          <label class="flex items-center gap-2 text-body-main text-n-slate-12">
            <Switch v-model="form.active" />
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.ACTIVE') }}
          </label>
        </div>
      </section>

      <section v-if="!showsVariantTable" class="flex flex-col gap-4">
        <h3 class="text-heading-2 text-n-slate-12">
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

      <section v-else class="flex flex-col gap-4">
        <div class="flex items-center justify-between">
          <h3 class="text-heading-2 text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.SECTIONS.VARIANTS') }}
          </h3>
          <Button
            icon="i-lucide-plus"
            :label="t('CATALOG.PRODUCT_FORM.ADD_VARIANT')"
            variant="faded"
            size="sm"
            @click="addVariant"
          />
        </div>
        <div
          v-for="(variant, index) in visibleVariants"
          :key="variant.id || `new-${index}`"
          class="grid items-end grid-cols-2 gap-3 p-3 border rounded-lg sm:grid-cols-[minmax(0,1fr)_minmax(0,2fr)_repeat(3,minmax(0,1fr))_auto] border-n-weak"
        >
          <Input
            v-model="variant.name"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.VARIANT_NAME')"
          />
          <Input
            v-model="variant.optionsText"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.OPTIONS')"
            :placeholder="t('CATALOG.PRODUCT_FORM.FIELDS.OPTIONS_PLACEHOLDER')"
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
            v-if="form.track_stock"
            v-model="variant.stock_quantity"
            type="number"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.STOCK')"
          />
          <div class="flex items-center justify-end gap-3 pb-2">
            <VariantImageInput
              v-if="variant.id"
              v-model="variant.image_url"
              :product-id="productId"
              :variant-id="variant.id"
            />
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
      </section>

      <section v-if="isKit" class="flex flex-col gap-4">
        <h3 class="text-heading-2 text-n-slate-12">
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

      <section class="flex flex-col gap-4">
        <div class="flex items-center justify-between">
          <h3 class="text-heading-2 text-n-slate-12">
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
        <div v-else class="flex flex-wrap gap-3">
          <div v-for="image in images" :key="image.id" class="relative group">
            <img
              :src="image.thumb_url"
              :alt="form.name"
              class="object-cover rounded-lg size-28"
            />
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

      <section v-if="isPersisted && !isService" class="flex flex-col gap-4">
        <div class="flex items-center justify-between">
          <div class="flex flex-col gap-1">
            <h3 class="text-heading-2 text-n-slate-12">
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
        <ul v-else class="flex flex-col divide-y divide-n-weak">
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

    <CatalogDeleteDialog
      ref="deleteDialogRef"
      :name="form.name"
      :is-loading="isDeleting"
      @confirm="deleteProduct"
    />
  </CatalogPageLayout>
</template>
