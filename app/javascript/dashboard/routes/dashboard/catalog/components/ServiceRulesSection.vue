<script setup>
import { ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CatalogRulesAPI from 'dashboard/api/catalog/rules';
import CatalogDeleteDialog from 'dashboard/components-next/Catalog/CatalogDeleteDialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ProductFormSection from './ProductFormSection.vue';
import RuleDialog from './RuleDialog.vue';
import { formatPrice, ruleAppliesTo } from '../helpers';

// The rules that offer a service: the products and categories Cosmos and the cart offer it with.
const props = defineProps({
  service: { type: Object, required: true },
  categories: { type: Array, required: true },
});

const { t } = useI18n();

const rules = ref([]);
const selectedRule = ref(null);
const ruleDialogRef = ref(null);
const deleteDialogRef = ref(null);

const fetchRules = async () => {
  const { data } = await CatalogRulesAPI.get({ kind: 'service' });
  rules.value = data.payload.filter(
    rule => rule.suggested_product.id === props.service.id
  );
};

const addRule = () =>
  ruleDialogRef.value.open({
    kind: 'service',
    scope: 'product',
    suggested_product: { id: props.service.id, name: props.service.name },
  });

const confirmDelete = rule => {
  selectedRule.value = rule;
  deleteDialogRef.value.open();
};

const deleteRule = async () => {
  try {
    await CatalogRulesAPI.delete(selectedRule.value.id);
    useAlert(t('CATALOG.COMMON.DELETE_SUCCESS'));
    await fetchRules();
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  } finally {
    deleteDialogRef.value.close();
  }
};

onMounted(fetchRules);
</script>

<template>
  <ProductFormSection
    :title="t('CATALOG.PRODUCT_FORM.SECTIONS.SERVICE_RULES')"
    :description="t('CATALOG.PRODUCT_FORM.SERVICE_RULES_DESCRIPTION')"
  >
    <template #actions>
      <Button
        :label="t('CATALOG.PRODUCT_FORM.LINK_PRODUCTS')"
        icon="i-lucide-link"
        variant="faded"
        color="slate"
        size="xs"
        @click="addRule"
      />
    </template>
    <p
      v-if="!rules.length"
      class="!m-0 px-3 py-2 rounded-lg text-body-main bg-n-amber-3 text-n-amber-11"
    >
      {{ t('CATALOG.PRODUCT_FORM.SERVICE_RULES_EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col !m-0 list-none border divide-y rounded-lg divide-n-weak border-n-weak"
    >
      <li
        v-for="rule in rules"
        :key="rule.id"
        class="flex items-center gap-3 px-4 py-2.5"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <span class="text-label text-n-slate-12">
            {{ ruleAppliesTo(rule, t) }}
          </span>
          <span class="flex flex-wrap items-center gap-2 text-label-small">
            <span class="text-n-slate-11">
              {{
                rule.price === null
                  ? t('CATALOG.RULES.OWN_PRICE')
                  : formatPrice(rule.price)
              }}
            </span>
            <span
              v-if="rule.automatic"
              class="px-1.5 rounded-full bg-n-blue-3 text-n-blue-11"
            >
              {{ t('CATALOG.RULES.AUTOMATIC') }}
            </span>
            <span
              v-if="!rule.active"
              class="px-1.5 rounded-full bg-n-slate-3 text-n-slate-11"
            >
              {{ t('CATALOG.COMMON.INACTIVE') }}
            </span>
          </span>
        </div>
        <Button
          icon="i-lucide-pencil"
          variant="ghost"
          color="slate"
          size="xs"
          :aria-label="t('CATALOG.COMMON.EDIT')"
          @click="ruleDialogRef.open(rule)"
        />
        <Button
          icon="i-lucide-trash-2"
          variant="ghost"
          color="ruby"
          size="xs"
          :aria-label="t('CATALOG.COMMON.DELETE')"
          @click="confirmDelete(rule)"
        />
      </li>
    </ul>
    <RuleDialog
      ref="ruleDialogRef"
      :categories="categories"
      @saved="fetchRules"
    />
    <CatalogDeleteDialog
      ref="deleteDialogRef"
      :name="service.name"
      @confirm="deleteRule"
    />
  </ProductFormSection>
</template>
