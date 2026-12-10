<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogFreightTablesAPI from 'dashboard/api/catalog/freightTables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { FREIGHT_KINDS } from '../constants';
import { formatZip } from '../helpers';

const emit = defineEmits(['saved']);
const { t } = useI18n();

const emptyRange = () => ({
  id: null,
  zip_start: '',
  zip_end: '',
  value: '',
  lead_days: '',
  label: '',
});

const emptyForm = () => ({
  id: null,
  name: '',
  kind: 'zip_range',
  lead_days: 0,
  origin_zip: '',
  price_per_km: '',
  fixed_fee: 0,
  min_value: 0,
  max_distance_km: '',
  reserve_value: '',
  position: 0,
  active: true,
  zip_ranges: [emptyRange()],
});

const form = ref(emptyForm());
// Saved ranges the admin removed, deleted on save.
const removedRangeIds = ref([]);
const isSaving = ref(false);
const dialogRef = ref(null);

const isDistance = computed(() => form.value.kind === 'distance');
const kindOptions = computed(() =>
  FREIGHT_KINDS.map(value => ({
    value,
    label: t(`CATALOG.FREIGHT.KINDS.${value}`),
  }))
);
const canSave = computed(() => {
  const { name, origin_zip, price_per_km, zip_ranges } = form.value;
  if (!name.trim()) return false;
  if (isDistance.value) return Boolean(origin_zip && price_per_km !== '');
  return zip_ranges.some(
    range => range.zip_start && range.zip_end && range.value !== ''
  );
});

const removeRange = range => {
  if (range.id) removedRangeIds.value.push(range.id);
  form.value.zip_ranges = form.value.zip_ranges.filter(item => item !== range);
};

const blankToNull = value => (value === '' || value === null ? null : value);

const rangesPayload = () => [
  ...form.value.zip_ranges
    .filter(range => range.zip_start || range.zip_end)
    .map(range => ({
      ...range,
      lead_days: blankToNull(range.lead_days),
    })),
  ...removedRangeIds.value.map(id => ({ id, _destroy: true })),
];

const save = async () => {
  isSaving.value = true;
  const distance = isDistance.value;
  const payload = {
    freight_table: {
      name: form.value.name,
      kind: form.value.kind,
      lead_days: form.value.lead_days || 0,
      position: form.value.position || 0,
      active: form.value.active,
      origin_zip: distance ? form.value.origin_zip : null,
      price_per_km: distance ? blankToNull(form.value.price_per_km) : null,
      fixed_fee: distance ? form.value.fixed_fee || 0 : 0,
      min_value: distance ? form.value.min_value || 0 : 0,
      max_distance_km: distance
        ? blankToNull(form.value.max_distance_km)
        : null,
      reserve_value: distance ? blankToNull(form.value.reserve_value) : null,
      // A distance table charges by km, so its ranges go.
      zip_ranges_attributes: distance
        ? form.value.zip_ranges
            .filter(range => range.id)
            .map(range => ({ id: range.id, _destroy: true }))
        : rangesPayload(),
    },
  };
  try {
    if (form.value.id) {
      await CatalogFreightTablesAPI.update(form.value.id, payload);
    } else {
      await CatalogFreightTablesAPI.create(payload);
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
  open: table => {
    removedRangeIds.value = [];
    form.value = table
      ? {
          ...table,
          origin_zip: formatZip(table.origin_zip),
          price_per_km: table.price_per_km ?? '',
          max_distance_km: table.max_distance_km ?? '',
          reserve_value: table.reserve_value ?? '',
          zip_ranges: table.zip_ranges.length
            ? table.zip_ranges.map(range => ({
                ...range,
                zip_start: formatZip(range.zip_start),
                zip_end: formatZip(range.zip_end),
                lead_days: range.lead_days ?? '',
                label: range.label || '',
              }))
            : [emptyRange()],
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
        ? t('CATALOG.FREIGHT.FORM.EDIT_TITLE')
        : t('CATALOG.FREIGHT.FORM.CREATE_TITLE')
    "
    :confirm-button-label="t('CATALOG.COMMON.SAVE')"
    :is-loading="isSaving"
    :disable-confirm-button="!canSave"
    width="2xl"
    overflow-y-auto
    @confirm="save"
  >
    <div class="flex flex-col gap-4">
      <div class="grid grid-cols-2 gap-4">
        <Input v-model="form.name" :label="t('CATALOG.FREIGHT.FORM.NAME')" />
        <label class="flex flex-col gap-1 text-label-small text-n-slate-12">
          {{ t('CATALOG.FREIGHT.FORM.KIND') }}
          <Select v-model="form.kind" :options="kindOptions" />
        </label>
      </div>

      <template v-if="isDistance">
        <div class="grid grid-cols-2 gap-4">
          <Input
            v-model="form.origin_zip"
            :label="t('CATALOG.FREIGHT.FORM.ORIGIN_ZIP')"
            :message="t('CATALOG.FREIGHT.FORM.ORIGIN_ZIP_HINT')"
            placeholder="01001-000"
          />
          <Input
            v-model="form.price_per_km"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.FREIGHT.FORM.PRICE_PER_KM')"
          />
          <Input
            v-model="form.fixed_fee"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.FREIGHT.FORM.FIXED_FEE')"
            :message="t('CATALOG.FREIGHT.FORM.FIXED_FEE_HINT')"
          />
          <Input
            v-model="form.min_value"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.FREIGHT.FORM.MIN_VALUE')"
            :message="t('CATALOG.FREIGHT.FORM.MIN_VALUE_HINT')"
          />
          <Input
            v-model="form.max_distance_km"
            type="number"
            min="0"
            step="0.1"
            :label="t('CATALOG.FREIGHT.FORM.MAX_DISTANCE')"
            :message="t('CATALOG.FREIGHT.FORM.MAX_DISTANCE_HINT')"
          />
          <Input
            v-model="form.reserve_value"
            type="number"
            min="0"
            step="0.01"
            :label="t('CATALOG.FREIGHT.FORM.RESERVE_VALUE')"
            :message="t('CATALOG.FREIGHT.FORM.RESERVE_VALUE_HINT')"
          />
        </div>
      </template>

      <div v-else class="flex flex-col gap-2">
        <span class="text-label-small text-n-slate-12">
          {{ t('CATALOG.FREIGHT.FORM.RANGES') }}
        </span>
        <div
          v-for="(range, index) in form.zip_ranges"
          :key="range.id || `new-${index}`"
          class="grid grid-cols-[1fr_1fr_6rem_5rem_1fr_auto] items-end gap-2"
        >
          <Input
            v-model="range.zip_start"
            :label="index ? '' : t('CATALOG.FREIGHT.FORM.ZIP_START')"
            placeholder="01000-000"
          />
          <Input
            v-model="range.zip_end"
            :label="index ? '' : t('CATALOG.FREIGHT.FORM.ZIP_END')"
            placeholder="09999-999"
          />
          <Input
            v-model="range.value"
            type="number"
            min="0"
            step="0.01"
            :label="index ? '' : t('CATALOG.FREIGHT.FORM.VALUE')"
          />
          <Input
            v-model="range.lead_days"
            type="number"
            min="0"
            :label="index ? '' : t('CATALOG.FREIGHT.FORM.DAYS')"
          />
          <Input
            v-model="range.label"
            :label="index ? '' : t('CATALOG.FREIGHT.FORM.LABEL')"
            :placeholder="t('CATALOG.FREIGHT.FORM.LABEL_PLACEHOLDER')"
          />
          <Button
            icon="i-lucide-trash-2"
            variant="ghost"
            color="ruby"
            size="sm"
            :aria-label="t('CATALOG.COMMON.DELETE')"
            @click="removeRange(range)"
          />
        </div>
        <Button
          icon="i-lucide-plus"
          :label="t('CATALOG.FREIGHT.FORM.ADD_RANGE')"
          variant="faded"
          size="sm"
          class="self-start"
          @click="form.zip_ranges.push(emptyRange())"
        />
        <p class="!m-0 text-label-small text-n-slate-11">
          {{ t('CATALOG.FREIGHT.FORM.RANGES_HINT') }}
        </p>
      </div>

      <div class="grid grid-cols-2 gap-4">
        <Input
          v-model="form.lead_days"
          type="number"
          min="0"
          :label="t('CATALOG.FREIGHT.FORM.LEAD_DAYS')"
          :message="
            isDistance ? '' : t('CATALOG.FREIGHT.FORM.LEAD_DAYS_RANGE_HINT')
          "
        />
        <Input
          v-model="form.position"
          type="number"
          min="0"
          :label="t('CATALOG.FREIGHT.FORM.POSITION')"
        />
      </div>
      <label class="flex items-center gap-2 text-body-main text-n-slate-12">
        <Switch v-model="form.active" />
        {{ t('CATALOG.FREIGHT.FORM.ACTIVE') }}
      </label>
    </div>
  </Dialog>
</template>
