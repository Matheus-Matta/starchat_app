<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import Button from 'dashboard/components-next/button/Button.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';

// Products picked by searching, shown as removable chips: [{ id, name }].
const props = defineProps({
  label: { type: String, required: true },
});
const products = defineModel({ type: Array, required: true });

const { t } = useI18n();
const options = ref([]);

const search = async query => {
  const { data } = await CatalogProductsAPI.get({ q: query || undefined });
  options.value = data.payload.map(product => ({
    value: product.id,
    label: product.name,
  }));
};

const add = id => {
  const option = options.value.find(item => item.value === id);
  if (option && !products.value.some(product => product.id === id)) {
    products.value = [...products.value, { id, name: option.label }];
  }
};

const remove = product => {
  products.value = products.value.filter(item => item.id !== product.id);
};
</script>

<template>
  <div class="flex flex-col gap-2">
    <span class="text-label-small text-n-slate-12">{{ props.label }}</span>
    <ComboBox
      model-value=""
      :options="options"
      :placeholder="t('CATALOG.RULES.FORM.ADD_PRODUCT')"
      :search-placeholder="t('CATALOG.RULES.FORM.SEARCH_PRODUCT')"
      :empty-state="t('CATALOG.RULES.FORM.NO_PRODUCTS_FOUND')"
      use-api-results
      @open="search('')"
      @search="search"
      @update:model-value="add"
    />
    <div v-if="products.length" class="flex flex-wrap gap-2">
      <span
        v-for="product in products"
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
          @click="remove(product)"
        />
      </span>
    </div>
  </div>
</template>
