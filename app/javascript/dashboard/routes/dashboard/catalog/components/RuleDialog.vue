<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogRulesAPI from 'dashboard/api/catalog/rules';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import { PRODUCT_KINDS, RULE_KINDS, RULE_SCOPES } from '../constants';

defineProps({
  categories: { type: Array, required: true },
});

const emit = defineEmits(['saved']);
const { t } = useI18n();

const emptyForm = () => ({
  id: null,
  kind: 'service',
  scope: 'category',
  suggested_product: null,
  category_ids: [],
  products: [],
  price_min: '',
  price_max: '',
  price: '',
  position: 10,
  active: true,
  automatic: false,
});

const form = ref(emptyForm());
const offeredOptions = ref([]);
const productOptions = ref([]);
const isSaving = ref(false);
const dialogRef = ref(null);

const kindOptions = computed(() =>
  RULE_KINDS.map(value => ({ value, label: t(`CATALOG.RULE_KINDS.${value}`) }))
);
const scopeOptions = computed(() =>
  RULE_SCOPES.map(value => ({
    value,
    label: t(`CATALOG.RULES.FORM.SCOPES.${value}`),
  }))
);
const canSave = computed(() => {
  const { suggested_product, scope, products, category_ids } = form.value;
  if (!suggested_product) return false;
  if (scope === 'product') return products.length > 0;
  return (
    category_ids.length > 0 ||
    form.value.price_min !== '' ||
    form.value.price_max !== ''
  );
});

const toOption = product => ({ value: product.id, label: product.name });

const searchProducts = async (query, kind) => {
  const { data } = await CatalogProductsAPI.get({
    kind,
    q: query || undefined,
  });
  return data.payload.map(product => ({ id: product.id, name: product.name }));
};

const searchOffered = async query => {
  const kind =
    form.value.kind === 'service'
      ? PRODUCT_KINDS.SERVICES
      : PRODUCT_KINDS.GOODS;
  offeredOptions.value = (await searchProducts(query, kind)).map(toOption);
};

const searchTargets = async query => {
  productOptions.value = (await searchProducts(query, PRODUCT_KINDS.GOODS)).map(
    toOption
  );
};

// Services can only be offered by service rules, so a kind change clears the choice.
const changeKind = () => {
  form.value.suggested_product = null;
  offeredOptions.value = [];
};

const selectOffered = id => {
  const option = offeredOptions.value.find(item => item.value === id);
  if (option) form.value.suggested_product = { id, name: option.label };
};

const addProduct = id => {
  const option = productOptions.value.find(item => item.value === id);
  if (option && !form.value.products.some(product => product.id === id)) {
    form.value.products.push({ id, name: option.label });
  }
};

const removeProduct = product => {
  form.value.products = form.value.products.filter(
    item => item.id !== product.id
  );
};

const blankToNull = value => (value === '' || value === null ? null : value);

const save = async () => {
  isSaving.value = true;
  const isCategoryScope = form.value.scope === 'category';
  const payload = {
    rule: {
      kind: form.value.kind,
      scope: form.value.scope,
      suggested_product_id: form.value.suggested_product.id,
      category_ids: isCategoryScope ? form.value.category_ids : [],
      product_ids: isCategoryScope
        ? []
        : form.value.products.map(product => product.id),
      price_min: isCategoryScope ? blankToNull(form.value.price_min) : null,
      price_max: isCategoryScope ? blankToNull(form.value.price_max) : null,
      price: blankToNull(form.value.price),
      position: form.value.position,
      active: form.value.active,
      automatic: form.value.kind === 'service' && form.value.automatic,
    },
  };
  try {
    if (form.value.id) {
      await CatalogRulesAPI.update(form.value.id, payload);
    } else {
      await CatalogRulesAPI.create(payload);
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
  // A saved rule to edit, or some fields to start a new one with (the offered service, the product).
  open: (rule = {}) => {
    form.value = {
      ...emptyForm(),
      ...rule,
      category_ids: (rule.categories || []).map(category => category.id),
      products: [...(rule.products || [])],
      price_min: rule.price_min ?? '',
      price_max: rule.price_max ?? '',
      price: rule.price ?? '',
    };
    offeredOptions.value = form.value.suggested_product
      ? [toOption(form.value.suggested_product)]
      : [];
    dialogRef.value.open();
  },
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="
      form.id
        ? t('CATALOG.RULES.FORM.EDIT_TITLE')
        : t('CATALOG.RULES.FORM.CREATE_TITLE')
    "
    :confirm-button-label="t('CATALOG.COMMON.SAVE')"
    :is-loading="isSaving"
    :disable-confirm-button="!canSave"
    overflow-y-auto
    @confirm="save"
  >
    <div class="flex flex-col gap-4">
      <div class="grid grid-cols-2 gap-4">
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.RULES.FORM.KIND') }}
          <Select
            v-model="form.kind"
            :options="kindOptions"
            @change="changeKind"
          />
        </label>
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.RULES.FORM.SCOPE') }}
          <Select v-model="form.scope" :options="scopeOptions" />
        </label>
      </div>

      <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
        {{ t('CATALOG.RULES.FORM.OFFERED_PRODUCT') }}
        <ComboBox
          :model-value="form.suggested_product?.id || ''"
          :options="offeredOptions"
          :placeholder="t('CATALOG.RULES.FORM.SEARCH_PRODUCT')"
          :search-placeholder="t('CATALOG.RULES.FORM.SEARCH_PRODUCT')"
          :empty-state="t('CATALOG.RULES.FORM.NO_PRODUCTS_FOUND')"
          use-api-results
          @open="searchOffered('')"
          @search="searchOffered"
          @update:model-value="selectOffered"
        />
      </label>

      <template v-if="form.scope === 'category'">
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.RULES.FORM.CATEGORIES') }}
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
        <div class="grid grid-cols-2 gap-4">
          <Input
            v-model="form.price_min"
            type="number"
            min="0"
            :label="t('CATALOG.RULES.FORM.PRICE_MIN')"
          />
          <Input
            v-model="form.price_max"
            type="number"
            min="0"
            :label="t('CATALOG.RULES.FORM.PRICE_MAX')"
          />
        </div>
      </template>

      <div v-else class="flex flex-col gap-2">
        <span class="text-label-small text-n-slate-12">
          {{ t('CATALOG.RULES.FORM.PRODUCTS') }}
        </span>
        <ComboBox
          model-value=""
          :options="productOptions"
          :placeholder="t('CATALOG.RULES.FORM.ADD_PRODUCT')"
          :search-placeholder="t('CATALOG.RULES.FORM.SEARCH_PRODUCT')"
          :empty-state="t('CATALOG.RULES.FORM.NO_PRODUCTS_FOUND')"
          use-api-results
          @open="searchTargets('')"
          @search="searchTargets"
          @update:model-value="addProduct"
        />
        <div class="flex flex-wrap gap-2">
          <span
            v-for="product in form.products"
            :key="product.id"
            class="inline-flex items-center gap-1 px-2 py-1 rounded-md bg-n-alpha-2 text-label-small text-n-slate-12"
          >
            {{ product.name }}
            <Button
              icon="i-lucide-x"
              variant="ghost"
              color="slate"
              size="xs"
              :aria-label="t('CATALOG.RULES.FORM.REMOVE_PRODUCT')"
              @click="removeProduct(product)"
            />
          </span>
        </div>
      </div>

      <div class="flex flex-col gap-4">
        <Input
          v-model="form.price"
          type="number"
          min="0"
          :label="t('CATALOG.RULES.FORM.PRICE')"
          :message="t('CATALOG.RULES.FORM.PRICE_HINT')"
        />
        <Input
          v-model="form.position"
          type="number"
          min="0"
          :label="t('CATALOG.RULES.FORM.POSITION')"
          :message="t('CATALOG.RULES.FORM.POSITION_HINT')"
        />
      </div>
      <label
        v-if="form.kind === 'service'"
        class="flex flex-col gap-1 text-body-main text-n-slate-12"
      >
        <span class="flex items-center gap-2">
          <Switch v-model="form.automatic" />
          {{ t('CATALOG.RULES.FORM.AUTOMATIC') }}
        </span>
        <span class="text-label-small text-n-slate-11">
          {{ t('CATALOG.RULES.FORM.AUTOMATIC_HINT') }}
        </span>
      </label>
      <label class="flex items-center gap-2 text-body-main text-n-slate-12">
        <Switch v-model="form.active" />
        {{ t('CATALOG.RULES.FORM.ACTIVE') }}
      </label>
    </div>
  </Dialog>
</template>
