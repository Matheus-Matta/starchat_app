<script setup>
import { ref, computed, watch, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import CatalogCategoriesAPI from 'dashboard/api/catalog/categories';
import CatalogBrandsAPI from 'dashboard/api/catalog/brands';
import CatalogServiceGroupsAPI from 'dashboard/api/catalog/serviceGroups';
import CatalogPageLayout from 'dashboard/components-next/Catalog/CatalogPageLayout.vue';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import VariantImageInput from '../components/VariantImageInput.vue';
import VariantGridEditor from '../components/VariantGridEditor.vue';
import VariantDetailsFields from '../components/VariantDetailsFields.vue';
import PaymentDiscountsEditor from '../components/PaymentDiscountsEditor.vue';
import ProductFormSection from '../components/ProductFormSection.vue';
import RuleDialog from '../components/RuleDialog.vue';
import ServiceRulesSection from '../components/ServiceRulesSection.vue';
import {
  PRODUCT_KINDS,
  PRODUCT_TYPES,
  SALE_METHODS,
  UNITS,
  VARIANT_DETAIL_NUMBERS,
  VARIANT_DETAIL_DATES,
} from '../constants';
import { formatPrice, toDateTimeInput, fromDateTimeInput } from '../helpers';

const props = defineProps({
  productId: { type: String, default: '' },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const DESCRIPTION_MAX_LENGTH = 5000;
const SKU_BASE_LENGTH = 8;
const SKU_VALUE_LENGTH = 3;

const newVariant = isDefault => ({
  id: null,
  sku: '',
  name: '',
  options: {},
  price: '',
  promotional_price: '',
  stock_quantity: 0,
  ...Object.fromEntries(
    [...VARIANT_DETAIL_NUMBERS, ...VARIANT_DETAIL_DATES].map(field => [
      field,
      '',
    ])
  ),
  barcode: '',
  backorder: false,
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
  service_group_id: '',
  track_stock: productType !== 'service',
  active: true,
  variants: [newVariant(true)],
  kit_components: [],
  payment_discounts: [],
});

const form = ref(
  emptyForm(route.query.kind === PRODUCT_KINDS.SERVICES ? 'service' : 'simple')
);
// The variation grid: [{ id, name: 'Color', values: ['Blue', 'Black'] }].
const grid = ref([]);
const images = ref([]);
// Photos picked before the product exists go up right after it is created.
const pendingImages = ref([]);
const suggestions = ref([]);
const categories = ref([]);
const brands = ref([]);
const serviceGroups = ref([]);
const componentOptions = ref([]);
const isLoading = ref(!!props.productId);
const isSaving = ref(false);
const isDeleting = ref(false);
const deleteDialogRef = ref(null);
const offerDialogRef = ref(null);
const fileInputRef = ref(null);

const isPersisted = computed(() => !!props.productId);
const isService = computed(() => form.value.product_type === 'service');
const isKit = computed(() => form.value.product_type === 'kit');
const isVariable = computed(() => form.value.product_type === 'variable');
const visibleVariants = computed(() =>
  form.value.variants.filter(variant => !variant._destroy)
);
const showsVariantTable = computed(
  () => isVariable.value || visibleVariants.value.length > 1
);
const defaultVariant = computed(() =>
  visibleVariants.value.find(variant => variant.is_default)
);
const keepsStock = computed(
  () => form.value.track_stock && !isService.value && !isKit.value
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
const serviceGroupOptions = computed(() => [
  { value: '', label: t('CATALOG.PRODUCT_FORM.NO_SERVICE_GROUP') },
  ...serviceGroups.value.map(group => ({ value: group.id, label: group.name })),
]);
const brandOptions = computed(() => [
  { value: '', label: t('CATALOG.PRODUCT_FORM.NO_BRAND') },
  ...brands.value.map(brand => ({ value: brand.id, label: brand.name })),
]);

const norm = text => String(text).trim().toLowerCase();

// The axes that count: named and with at least one value.
const gridAxes = computed(() =>
  grid.value
    .map(axis => ({ name: axis.name.trim(), values: axis.values }))
    .filter(axis => axis.name && axis.values.length)
);

const gridFromVariants = variants => {
  const axes = new Map();
  variants.forEach(variant =>
    Object.entries(variant.options || {}).forEach(([name, value]) => {
      const values = axes.get(name) || [];
      if (!values.includes(value)) values.push(value);
      axes.set(name, values);
    })
  );
  return [...axes.entries()].map(([name, values], index) => ({
    id: `loaded-${index}`,
    name,
    values,
  }));
};

const valueOn = (variant, axisName) =>
  Object.entries(variant.options || {}).find(
    ([name]) => norm(name) === norm(axisName)
  )?.[1];

// Every combination of the grid becomes a variant, as in Starrp: a variant that is
// still in the grid keeps its SKU, price and stock; one missing a new axis takes its
// first value; one whose value left the grid is removed on save, and comes back as it
// was if the value returns before saving.
// Variants that left the grid before being saved, kept to come back as they were.
let unsavedShelf = [];

const rebuildVariants = () => {
  const axes = gridAxes.value;
  if (!axes.length) return;

  const current = form.value.variants.filter(variant => !variant._destroy);
  const removed = [
    ...form.value.variants.filter(variant => variant._destroy),
    ...unsavedShelf,
  ];
  const leftovers = [];
  const byKey = new Map();
  [...current]
    .sort((a, b) => Number(b.is_default) - Number(a.is_default))
    .forEach(variant => {
      let lost = false;
      const values = axes.map(axis => {
        const own = valueOn(variant, axis.name);
        if (own === undefined) return axis.values[0];
        const match = axis.values.find(value => norm(value) === norm(own));
        if (match === undefined) lost = true;
        return match;
      });
      const key = values.map(norm).join('|');
      if (lost || byKey.has(key)) leftovers.push(variant);
      else byKey.set(key, { variant, values });
    });

  const keyOf = variant =>
    axes.map(axis => norm(valueOn(variant, axis.name) ?? '')).join('|');
  const startingPrice = (defaultVariant.value || current[0])?.price ?? '';
  const combos = axes.reduce(
    (all, axis) =>
      all.flatMap(combo => axis.values.map(value => [...combo, value])),
    [[]]
  );
  const rows = combos.map(combo => {
    const key = combo.map(norm).join('|');
    const restored = removed.find(variant => keyOf(variant) === key);
    if (restored) removed.splice(removed.indexOf(restored), 1);
    const variant = byKey.get(key)?.variant ||
      restored || { ...newVariant(false), price: startingPrice };
    variant._destroy = false;
    variant.options = Object.fromEntries(
      axes.map((axis, index) => [axis.name, combo[index]])
    );
    return variant;
  });

  const mainIndex = Math.max(
    0,
    rows.findIndex(variant => variant.is_default)
  );
  rows.forEach((variant, index) => {
    variant.is_default = index === mainIndex;
  });
  const shelved = [...leftovers, ...removed].map(variant =>
    Object.assign(variant, { _destroy: true, is_default: false })
  );
  unsavedShelf = shelved.filter(variant => !variant.id);
  form.value.variants = [...rows, ...shelved.filter(variant => variant.id)];
};

// Renaming an attribute (Color -> Colour) renames it in the variants instead of
// treating it as a new attribute; the axis is followed by its id while it is typed.
const axisNames = new Map();
const renameAxes = () => {
  grid.value.forEach(axis => {
    const name = axis.name.trim();
    const previous = axisNames.get(axis.id);
    if (!name) return;
    if (previous && previous !== name) {
      form.value.variants.forEach(variant => {
        if (!(previous in variant.options)) return;
        const { [previous]: value, ...rest } = variant.options;
        variant.options = { ...rest, [name]: value };
      });
    }
    axisNames.set(axis.id, name);
  });
};

watch(
  [grid, () => form.value.product_type],
  () => {
    if (!isVariable.value) return;
    renameAxes();
    rebuildVariants();
  },
  { deep: true }
);

const selectType = type => {
  form.value.product_type = type;
  if (type === 'service') form.value.track_stock = false;
  if (type === 'variable' && !grid.value.length) {
    grid.value = [{ id: 'first', name: '', values: [] }];
  }
};

// The SKU a variant gets when left blank: the reference (or name) and the first
// letters of each value, as CAM-AZU-P.
const skuCode = (text, length) =>
  String(text)
    .normalize('NFD')
    .replace(/[^A-Za-z0-9]/g, '')
    .toUpperCase()
    .slice(0, length);
const skuBase = computed(
  () =>
    skuCode(form.value.reference || form.value.name, SKU_BASE_LENGTH) || 'SKU'
);
const suggestedSku = variant =>
  [
    skuBase.value,
    ...Object.values(variant.options || {}).map(
      value => skuCode(value, SKU_VALUE_LENGTH) || 'X'
    ),
  ].join('-');

// Without a name of its own, a variant is called by its values ("Blue / M").
const variantName = variant => {
  const values = Object.values(variant.options || {});
  return values.length ? values.join(' / ') : variant.name;
};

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
    service_group_id: product.service_group?.id || '',
    track_stock: product.track_stock,
    active: product.active,
    variants: product.variants.map(variant => ({
      ...variant,
      name: variant.name || '',
      options: { ...variant.options },
      promotional_price: variant.promotional_price ?? '',
      stock_quantity: Number(variant.stock_quantity),
      ...Object.fromEntries(
        VARIANT_DETAIL_NUMBERS.map(field => [field, variant[field] ?? ''])
      ),
      ...Object.fromEntries(
        VARIANT_DETAIL_DATES.map(field => [
          field,
          toDateTimeInput(variant[field]),
        ])
      ),
      barcode: variant.barcode || '',
      _destroy: false,
    })),
    kit_components: (product.kit_components || []).map(component => ({
      ...component,
      _destroy: false,
    })),
    payment_discounts: product.payment_discounts.map(discount => ({
      ...discount,
      payment_methods: [...discount.payment_methods],
    })),
  };
  grid.value = gridFromVariants(product.variants);
  unsavedShelf = [];
  axisNames.clear();
  grid.value.forEach(axis => axisNames.set(axis.id, axis.name));
  images.value = product.images;
};

// A new rule that offers something with this product, the product already chosen.
const addOffer = () =>
  offerDialogRef.value.open({
    kind: 'service',
    scope: 'product',
    products: [{ id: Number(props.productId), name: form.value.name }],
  });

const fetchSuggestions = async () => {
  if (isService.value) return;
  const { data } = await CatalogProductsAPI.suggestions(props.productId);
  suggestions.value = data.payload;
};

const blankToNull = value => (value === '' ? null : value);

// Blank SKUs are filled in; two values with the same first letters get a number.
const payloadSkus = () => {
  const taken = new Set(
    visibleVariants.value.map(variant => variant.sku.trim()).filter(Boolean)
  );
  return new Map(
    form.value.variants.map(variant => {
      const typed = variant.sku.trim();
      if (typed || variant._destroy) return [variant, typed];
      const base = suggestedSku(variant);
      let sku = base;
      for (let suffix = 2; taken.has(sku); suffix += 1)
        sku = `${base}-${suffix}`;
      taken.add(sku);
      return [variant, sku];
    })
  );
};

const buildPayload = () => {
  const skus = payloadSkus();
  return {
    product: {
      name: form.value.name,
      reference: blankToNull(form.value.reference),
      product_type: form.value.product_type,
      sale_method: form.value.sale_method,
      unit: form.value.unit,
      description: form.value.description,
      category_id: blankToNull(form.value.category_id),
      brand_id: blankToNull(form.value.brand_id),
      service_group_id: isService.value
        ? blankToNull(form.value.service_group_id)
        : null,
      track_stock: form.value.track_stock,
      active: form.value.active,
      variants_attributes: form.value.variants.map(variant => ({
        id: variant.id,
        sku: skus.get(variant),
        name: variantName(variant),
        options: variant.options,
        price: variant.price,
        promotional_price: blankToNull(variant.promotional_price),
        stock_quantity: variant.stock_quantity,
        ...Object.fromEntries(
          VARIANT_DETAIL_NUMBERS.map(field => [
            field,
            blankToNull(variant[field]),
          ])
        ),
        ...Object.fromEntries(
          VARIANT_DETAIL_DATES.map(field => [
            field,
            fromDateTimeInput(variant[field]),
          ])
        ),
        barcode: blankToNull(variant.barcode),
        backorder: variant.backorder,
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
      payment_discounts_attributes: form.value.payment_discounts.map(
        ({ id, kind, value, payment_methods, _destroy }) => ({
          id,
          kind,
          value,
          payment_methods,
          _destroy,
        })
      ),
    },
  };
};

const releasePendingImages = () => {
  pendingImages.value.forEach(image => URL.revokeObjectURL(image.url));
  pendingImages.value = [];
};

const saveProduct = async () => {
  isSaving.value = true;
  try {
    const { data } = isPersisted.value
      ? await CatalogProductsAPI.update(props.productId, buildPayload())
      : await CatalogProductsAPI.create(buildPayload());
    if (isPersisted.value) {
      applyProduct(data);
      await fetchSuggestions();
    } else {
      if (pendingImages.value.length) {
        await CatalogProductsAPI.attachImages(
          data.id,
          pendingImages.value.map(image => image.file)
        );
        releasePendingImages();
      }
      router.replace({
        name: 'catalog_product_edit',
        params: { productId: String(data.id) },
      });
    }
    useAlert(t('CATALOG.COMMON.SAVE_SUCCESS'));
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

// Details stay folded: most variants only need price and stock.
const showDefaultDetails = ref(false);
const expandedVariants = ref(new Set());
const toggleVariantDetails = variant => {
  const expanded = new Set(expandedVariants.value);
  if (expanded.has(variant)) expanded.delete(variant);
  else expanded.add(variant);
  expandedVariants.value = expanded;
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
  event.target.value = '';
  if (!files.length) return;
  if (!isPersisted.value) {
    pendingImages.value.push(
      ...files.map(file => ({ file, url: URL.createObjectURL(file) }))
    );
    return;
  }
  try {
    const { data } = await CatalogProductsAPI.attachImages(
      props.productId,
      files
    );
    images.value = data.images;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  }
};

const removePendingImage = image => {
  URL.revokeObjectURL(image.url);
  pendingImages.value = pendingImages.value.filter(item => item !== image);
};

const deleteImage = async image => {
  try {
    await CatalogProductsAPI.deleteImage(props.productId, image.id);
    images.value = images.value.filter(item => item.id !== image.id);
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  }
};

const gallery = computed(() =>
  isPersisted.value
    ? images.value.map(image => ({
        key: image.id,
        url: image.thumb_url,
        image,
      }))
    : pendingImages.value.map(image => ({
        key: image.url,
        url: image.url,
        pending: image,
      }))
);

const removeFromGallery = item =>
  item.pending ? removePendingImage(item.pending) : deleteImage(item.image);

// Creating a product swaps the route to its edit page while reusing this component.
const load = async () => {
  try {
    const [categoriesResponse, brandsResponse, groupsResponse] =
      await Promise.all([
        CatalogCategoriesAPI.get(),
        CatalogBrandsAPI.get(),
        CatalogServiceGroupsAPI.get(),
      ]);
    categories.value = categoriesResponse.data.payload;
    brands.value = brandsResponse.data.payload;
    serviceGroups.value = groupsResponse.data.payload;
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
onBeforeUnmount(releasePendingImages);
</script>

<template>
  <CatalogPageLayout
    :title="pageTitle"
    :kicker="
      isPersisted
        ? t('CATALOG.PRODUCT_FORM.KICKER_EDIT')
        : t('CATALOG.PRODUCT_FORM.KICKER_NEW')
    "
    :description="
      isPersisted
        ? t('CATALOG.PRODUCT_FORM.SUBTITLE_EDIT')
        : t('CATALOG.PRODUCT_FORM.SUBTITLE_NEW')
    "
    :is-loading="isLoading"
  >
    <template #actions>
      <Button
        :label="t('CATALOG.COMMON.CANCEL')"
        variant="outline"
        color="slate"
        size="sm"
        @click="router.push({ name: listRouteName })"
      />
      <Button
        :label="t('CATALOG.COMMON.SAVE')"
        size="sm"
        :is-loading="isSaving"
        @click="saveProduct"
      />
    </template>

    <div class="flex flex-col gap-5">
      <ProductFormSection :title="t('CATALOG.PRODUCT_FORM.SECTIONS.DETAILS')">
        <div class="grid grid-cols-1 gap-x-5 gap-y-4 sm:grid-cols-2">
          <Input
            v-model="form.name"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.NAME')"
          />
          <Input
            v-model="form.reference"
            :label="t('CATALOG.PRODUCT_FORM.FIELDS.REFERENCE')"
          />
          <div class="flex flex-col gap-1 sm:col-span-2">
            <span class="text-label-small text-n-slate-12">
              {{ t('CATALOG.PRODUCT_FORM.FIELDS.TYPE') }}
            </span>
            <div
              class="flex flex-wrap self-start gap-1 p-1 rounded-lg bg-n-alpha-2"
            >
              <button
                v-for="option in typeOptions"
                :key="option.value"
                type="button"
                class="px-3 py-1.5 rounded-md text-body-main"
                :class="
                  form.product_type === option.value
                    ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                    : 'text-n-slate-11 hover:text-n-slate-12'
                "
                @click="selectType(option.value)"
              >
                {{ option.label }}
              </button>
            </div>
          </div>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.CATEGORY') }}
            <Select v-model="form.category_id" :options="categoryOptions" />
          </label>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.BRAND') }}
            <Select v-model="form.brand_id" :options="brandOptions" />
          </label>
          <label
            v-if="isService"
            class="flex flex-col gap-1 text-label-small text-n-slate-12"
          >
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.SERVICE_GROUP') }}
            <Select
              v-model="form.service_group_id"
              :options="serviceGroupOptions"
            />
          </label>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.UNIT') }}
            <Select v-model="form.unit" :options="unitOptions" />
          </label>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
            {{ t('CATALOG.PRODUCT_FORM.FIELDS.SALE_METHOD') }}
            <Select v-model="form.sale_method" :options="saleMethodOptions" />
          </label>
          <div class="flex flex-wrap gap-x-10 gap-y-4 sm:col-span-2">
            <label class="flex flex-col gap-2 text-label-small text-n-slate-12">
              {{ t('CATALOG.PRODUCT_FORM.FIELDS.ACTIVE') }}
              <Switch v-model="form.active" />
            </label>
            <label
              v-if="!isService"
              class="flex flex-col gap-2 text-label-small text-n-slate-12"
            >
              {{ t('CATALOG.PRODUCT_FORM.FIELDS.TRACK_STOCK') }}
              <Switch v-model="form.track_stock" />
            </label>
          </div>
        </div>
      </ProductFormSection>

      <ProductFormSection
        :title="t('CATALOG.PRODUCT_FORM.SECTIONS.IMAGES')"
        :description="t('CATALOG.PRODUCT_FORM.IMAGES_HINT')"
      >
        <template #actions>
          <Button
            icon="i-lucide-upload"
            :label="t('CATALOG.PRODUCT_FORM.UPLOAD_IMAGES')"
            variant="faded"
            size="xs"
            @click="fileInputRef.click()"
          />
        </template>
        <input
          ref="fileInputRef"
          type="file"
          accept="image/jpeg,image/png,image/webp"
          multiple
          class="hidden"
          @change="uploadImages"
        />
        <button
          v-if="!gallery.length"
          type="button"
          class="flex flex-col items-center justify-center gap-2 py-8 border border-dashed rounded-lg border-n-weak text-n-slate-11 hover:bg-n-alpha-1"
          @click="fileInputRef.click()"
        >
          <span class="i-lucide-image-plus size-6" />
          <span class="text-body-main">
            {{ t('CATALOG.PRODUCT_FORM.IMAGES_EMPTY') }}
          </span>
        </button>
        <div v-else class="flex flex-wrap gap-3">
          <div
            v-for="(item, index) in gallery"
            :key="item.key"
            class="relative group"
          >
            <img
              :src="item.url"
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
              @click="removeFromGallery(item)"
            />
          </div>
        </div>
      </ProductFormSection>

      <ProductFormSection
        v-if="isVariable"
        :title="t('CATALOG.PRODUCT_FORM.SECTIONS.GRID')"
        :description="t('CATALOG.PRODUCT_FORM.GRID.DESCRIPTION')"
      >
        <VariantGridEditor v-model="grid" />
      </ProductFormSection>

      <ProductFormSection
        v-if="!showsVariantTable"
        :title="t('CATALOG.PRODUCT_FORM.SECTIONS.PRICING')"
      >
        <template v-if="defaultVariant">
          <div class="grid grid-cols-1 gap-x-5 gap-y-4 sm:grid-cols-2">
            <Input
              v-model="defaultVariant.sku"
              :label="t('CATALOG.PRODUCT_FORM.FIELDS.SKU')"
              :placeholder="suggestedSku(defaultVariant)"
            />
            <Input
              v-if="keepsStock"
              v-model="defaultVariant.stock_quantity"
              type="number"
              :label="t('CATALOG.PRODUCT_FORM.FIELDS.STOCK')"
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
          </div>
          <Button
            :icon="
              showDefaultDetails
                ? 'i-lucide-chevron-up'
                : 'i-lucide-chevron-down'
            "
            :label="t('CATALOG.PRODUCT_FORM.DETAILS.TOGGLE')"
            variant="ghost"
            color="slate"
            size="sm"
            class="self-start"
            @click="showDefaultDetails = !showDefaultDetails"
          />
          <VariantDetailsFields
            v-if="showDefaultDetails"
            :model-value="defaultVariant"
            :keeps-stock="keepsStock"
          />
        </template>
      </ProductFormSection>

      <ProductFormSection
        v-else
        :title="t('CATALOG.PRODUCT_FORM.SECTIONS.VARIANTS')"
        :description="t('CATALOG.PRODUCT_FORM.VARIANTS_DESCRIPTION')"
      >
        <template v-if="!isVariable" #actions>
          <Button
            icon="i-lucide-plus"
            :label="t('CATALOG.PRODUCT_FORM.ADD_VARIANT')"
            variant="faded"
            size="xs"
            @click="addVariant"
          />
        </template>
        <p
          v-if="isVariable && !gridAxes.length"
          class="!m-0 text-body-main text-n-slate-11"
        >
          {{ t('CATALOG.PRODUCT_FORM.GRID.EMPTY') }}
        </p>
        <div v-else class="overflow-x-auto border rounded-lg border-n-weak">
          <table class="w-full text-body-main">
            <thead class="bg-n-alpha-1">
              <tr class="text-label-small text-n-slate-11">
                <th class="px-3 py-2.5 font-medium text-start">
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.VARIANT_NAME') }}
                </th>
                <th class="px-3 py-2.5 font-medium text-start">
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.SKU') }}
                </th>
                <th class="px-3 py-2.5 font-medium text-start">
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.PRICE') }}
                </th>
                <th class="px-3 py-2.5 font-medium text-start">
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.PROMOTIONAL_PRICE') }}
                </th>
                <th
                  v-if="keepsStock"
                  class="px-3 py-2.5 font-medium text-start"
                >
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.STOCK') }}
                </th>
                <th class="px-3 py-2.5 font-medium text-start">
                  {{ t('CATALOG.PRODUCT_FORM.FIELDS.ACTIVE') }}
                </th>
                <th class="px-3 py-2.5" />
              </tr>
            </thead>
            <tbody class="divide-y divide-n-weak">
              <template
                v-for="(variant, index) in visibleVariants"
                :key="variant.id || `new-${index}`"
              >
                <tr :class="{ 'opacity-60': !variant.active }">
                  <td class="px-3 py-2.5">
                    <div class="flex items-center gap-2 min-w-[10rem]">
                      <button
                        v-tooltip.top="t('CATALOG.PRODUCT_FORM.FIELDS.DEFAULT')"
                        type="button"
                        class="size-4 shrink-0"
                        :class="
                          variant.is_default
                            ? 'i-lucide-star text-n-amber-9'
                            : 'i-lucide-star text-n-slate-8 hover:text-n-amber-9'
                        "
                        :aria-label="t('CATALOG.PRODUCT_FORM.FIELDS.DEFAULT')"
                        @click="setDefaultVariant(variant)"
                      />
                      <VariantImageInput
                        v-if="variant.id"
                        v-model="variant.image_url"
                        :product-id="productId"
                        :variant-id="variant.id"
                      />
                      <div
                        v-if="Object.keys(variant.options).length"
                        class="flex flex-wrap gap-1"
                      >
                        <span
                          v-for="value in Object.values(variant.options)"
                          :key="value"
                          class="px-2 py-0.5 rounded-md text-label-small bg-n-alpha-2 text-n-slate-12"
                        >
                          {{ value }}
                        </span>
                      </div>
                      <Input
                        v-else
                        v-model="variant.name"
                        size="sm"
                        :aria-label="
                          t('CATALOG.PRODUCT_FORM.FIELDS.VARIANT_NAME')
                        "
                      />
                      <span
                        v-if="!variant.id"
                        class="px-1.5 rounded-full text-label-small bg-n-blue-3 text-n-blue-11"
                      >
                        {{ t('CATALOG.PRODUCT_FORM.NEW_VARIANT') }}
                      </span>
                    </div>
                  </td>
                  <td class="px-3 py-2.5">
                    <Input
                      v-model="variant.sku"
                      size="sm"
                      :placeholder="suggestedSku(variant)"
                      :aria-label="t('CATALOG.PRODUCT_FORM.FIELDS.SKU')"
                    />
                  </td>
                  <td class="px-3 py-2.5">
                    <Input
                      v-model="variant.price"
                      type="number"
                      min="0"
                      size="sm"
                      :aria-label="t('CATALOG.PRODUCT_FORM.FIELDS.PRICE')"
                    />
                  </td>
                  <td class="px-3 py-2.5">
                    <Input
                      v-model="variant.promotional_price"
                      type="number"
                      min="0"
                      size="sm"
                      :aria-label="
                        t('CATALOG.PRODUCT_FORM.FIELDS.PROMOTIONAL_PRICE')
                      "
                    />
                  </td>
                  <td v-if="keepsStock" class="px-3 py-2.5">
                    <Input
                      v-model="variant.stock_quantity"
                      type="number"
                      size="sm"
                      :aria-label="t('CATALOG.PRODUCT_FORM.FIELDS.STOCK')"
                    />
                  </td>
                  <td class="px-3 py-2.5">
                    <Switch v-model="variant.active" />
                  </td>
                  <td class="px-3 py-2.5 text-end">
                    <div class="flex justify-end gap-1">
                      <Button
                        :icon="
                          expandedVariants.has(variant)
                            ? 'i-lucide-chevron-up'
                            : 'i-lucide-chevron-down'
                        "
                        variant="ghost"
                        color="slate"
                        size="sm"
                        :aria-label="t('CATALOG.PRODUCT_FORM.DETAILS.TOGGLE')"
                        @click="toggleVariantDetails(variant)"
                      />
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
                  </td>
                </tr>
                <tr v-if="expandedVariants.has(variant)">
                  <td colspan="7" class="px-3 py-3 bg-n-alpha-1">
                    <VariantDetailsFields
                      :model-value="variant"
                      :keeps-stock="keepsStock"
                    />
                  </td>
                </tr>
              </template>
            </tbody>
          </table>
        </div>
      </ProductFormSection>

      <ProductFormSection
        v-if="isKit"
        :title="t('CATALOG.PRODUCT_FORM.SECTIONS.KIT')"
      >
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
          class="!m-0 text-body-main text-n-slate-11"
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
      </ProductFormSection>

      <ProductFormSection
        :title="t('CATALOG.PRODUCT_FORM.SECTIONS.PAYMENT_DISCOUNTS')"
        :description="t('CATALOG.PAYMENT_DISCOUNTS.DESCRIPTION')"
      >
        <PaymentDiscountsEditor v-model="form.payment_discounts" />
      </ProductFormSection>

      <ProductFormSection
        v-if="isPersisted && !isService"
        :title="t('CATALOG.PRODUCT_FORM.SECTIONS.SUGGESTIONS')"
        :description="t('CATALOG.PRODUCT_FORM.SUGGESTIONS_DESCRIPTION')"
      >
        <template #actions>
          <Button
            :label="t('CATALOG.PRODUCT_FORM.MANAGE_RULES')"
            variant="link"
            size="xs"
            @click="router.push({ name: 'catalog_rules_index' })"
          />
          <Button
            :label="t('CATALOG.PRODUCT_FORM.ADD_OFFER')"
            icon="i-lucide-plus"
            variant="faded"
            color="slate"
            size="xs"
            @click="addOffer"
          />
        </template>
        <p
          v-if="!suggestions.length"
          class="!m-0 text-body-main text-n-slate-11"
        >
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
      </ProductFormSection>

      <ServiceRulesSection
        v-if="isPersisted && isService"
        :service="{ id: Number(productId), name: form.name }"
        :categories="categories"
      />

      <ProductFormSection
        :title="t('CATALOG.PRODUCT_FORM.FIELDS.DESCRIPTION')"
        collapsible
      >
        <TextArea
          v-model="form.description"
          :max-length="DESCRIPTION_MAX_LENGTH"
          auto-height
        />
      </ProductFormSection>

      <footer
        class="sticky bottom-0 z-10 flex items-center justify-between gap-3 px-5 py-3 border shadow-md rounded-xl border-n-weak bg-n-solid-1/95 backdrop-blur"
      >
        <Button
          v-if="isPersisted"
          :label="t('CATALOG.COMMON.DELETE')"
          variant="faded"
          color="ruby"
          size="sm"
          @click="deleteDialogRef.open()"
        />
        <div class="flex gap-2 ms-auto">
          <Button
            :label="t('CATALOG.COMMON.CANCEL')"
            variant="outline"
            color="slate"
            size="sm"
            @click="router.push({ name: listRouteName })"
          />
          <Button
            :label="t('CATALOG.COMMON.SAVE')"
            size="sm"
            :is-loading="isSaving"
            @click="saveProduct"
          />
        </div>
      </footer>
    </div>

    <RuleDialog
      ref="offerDialogRef"
      :categories="categories"
      @saved="fetchSuggestions"
    />
    <CatalogDeleteDialog
      ref="deleteDialogRef"
      :name="form.name"
      :is-loading="isDeleting"
      @confirm="deleteProduct"
    />
  </CatalogPageLayout>
</template>
