<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';

// The variation grid: each axis (Color, Size) with its values. The product form turns
// every combination into a variant (Size P, M × Color Blue, Black = 4 variants).
const axes = defineModel({ type: Array, required: true });

const { t } = useI18n();

// What is being typed in each axis, before Enter or a comma turns it into a value.
const drafts = ref({});

const combinations = computed(() => {
  const counts = axes.value
    .filter(axis => axis.name.trim())
    .map(axis => axis.values.length)
    .filter(Boolean);
  return counts.length ? counts.reduce((total, count) => total * count, 1) : 0;
});

const addValues = (axis, text) => {
  const typed = text
    .split(',')
    .map(value => value.trim())
    .filter(Boolean);
  const known = axis.values.map(value => value.toLowerCase());
  typed.forEach(value => {
    if (known.includes(value.toLowerCase())) return;
    known.push(value.toLowerCase());
    axis.values.push(value);
  });
  drafts.value[axis.id] = '';
};

const onDraftInput = (axis, text) => {
  if (text.includes(',')) addValues(axis, text);
  else drafts.value[axis.id] = text;
};

const removeValue = (axis, value) => {
  axis.values.splice(axis.values.indexOf(value), 1);
};

const removeLastValue = axis => {
  if (!drafts.value[axis.id]) axis.values.pop();
};

let axisSeq = 0;
const addAxis = () => {
  axisSeq += 1;
  axes.value.push({ id: `axis-${axisSeq}`, name: '', values: [] });
};

const removeAxis = axis => {
  axes.value.splice(axes.value.indexOf(axis), 1);
};
</script>

<template>
  <div class="flex flex-col gap-3">
    <div
      v-for="axis in axes"
      :key="axis.id"
      class="grid items-start grid-cols-1 gap-2 sm:grid-cols-[14rem_minmax(0,1fr)_auto]"
    >
      <Input
        v-model="axis.name"
        :placeholder="t('CATALOG.PRODUCT_FORM.GRID.AXIS_PLACEHOLDER')"
        :aria-label="t('CATALOG.PRODUCT_FORM.GRID.AXIS')"
      />
      <div
        class="flex flex-wrap items-center gap-1.5 min-h-10 px-2 py-1.5 rounded-lg outline outline-1 -outline-offset-1 outline-n-weak bg-n-alpha-black2 focus-within:outline-n-brand"
      >
        <span
          v-for="value in axis.values"
          :key="value"
          class="flex items-center gap-1 ps-2 pe-1 py-0.5 rounded-md text-label-small bg-n-alpha-2 text-n-slate-12"
        >
          {{ value }}
          <button
            type="button"
            class="i-lucide-x size-3 text-n-slate-10 hover:text-n-slate-12"
            :aria-label="t('CATALOG.PRODUCT_FORM.GRID.REMOVE_VALUE')"
            @click="removeValue(axis, value)"
          />
        </span>
        <input
          :value="drafts[axis.id] || ''"
          type="text"
          class="flex-1 min-w-[8rem] !m-0 !p-0 !border-0 !bg-transparent !outline-none !shadow-none text-body-main text-n-slate-12"
          :placeholder="t('CATALOG.PRODUCT_FORM.GRID.VALUES_PLACEHOLDER')"
          :aria-label="t('CATALOG.PRODUCT_FORM.GRID.VALUES')"
          @input="onDraftInput(axis, $event.target.value)"
          @keydown.enter.prevent="addValues(axis, drafts[axis.id] || '')"
          @keydown.delete="removeLastValue(axis)"
          @blur="addValues(axis, drafts[axis.id] || '')"
        />
      </div>
      <Button
        icon="i-lucide-x"
        variant="ghost"
        color="slate"
        size="sm"
        :aria-label="t('CATALOG.PRODUCT_FORM.GRID.REMOVE_AXIS')"
        @click="removeAxis(axis)"
      />
    </div>
    <div class="flex flex-wrap items-center justify-between gap-3">
      <Button
        icon="i-lucide-plus"
        :label="t('CATALOG.PRODUCT_FORM.GRID.ADD_AXIS')"
        variant="faded"
        color="slate"
        size="sm"
        @click="addAxis"
      />
      <span v-if="combinations" class="text-label-small text-n-slate-11">
        {{
          t(
            'CATALOG.PRODUCT_FORM.GRID.COMBINATIONS',
            { count: combinations },
            combinations
          )
        }}
      </span>
    </div>
  </div>
</template>
