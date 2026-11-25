<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogCustomersAPI from 'dashboard/api/catalog/customers';
import CatalogZipCodesAPI from 'dashboard/api/catalog/zipCodes';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { formatZip } from 'dashboard/routes/dashboard/catalog/helpers';

// An address in the NF-e format, as in Starrp. Typing the CEP fills in the rest.
const props = defineProps({
  contactId: { type: [Number, String], required: true },
});

const emit = defineEmits(['saved']);
const { t } = useI18n();

const ZIP_DIGITS = 8;

const emptyForm = () => ({
  id: null,
  label: '',
  zip_code: '',
  street: '',
  number: '',
  complement: '',
  district: '',
  city: '',
  city_ibge: '',
  state: '',
  reference: '',
  is_default: false,
  is_billing: false,
});

const form = ref(emptyForm());
const dialogRef = ref(null);
const isSaving = ref(false);
const isLookingUp = ref(false);

const canSave = computed(() => {
  const { zip_code, street, city, state } = form.value;
  return (
    zip_code.replace(/\D/g, '').length === ZIP_DIGITS &&
    street.trim() &&
    city.trim() &&
    state.trim().length === 2
  );
});

const lookupZip = async () => {
  if (form.value.zip_code.replace(/\D/g, '').length !== ZIP_DIGITS) return;
  isLookingUp.value = true;
  try {
    const { data } = await CatalogZipCodesAPI.lookup(form.value.zip_code);
    form.value = { ...form.value, ...data, zip_code: formatZip(data.zip_code) };
  } catch (error) {
    useAlert(parseAPIErrorResponse(error));
  } finally {
    isLookingUp.value = false;
  }
};

const save = async () => {
  isSaving.value = true;
  const { id, ...address } = form.value;
  try {
    if (id) {
      await CatalogCustomersAPI.updateAddress(props.contactId, id, address);
    } else {
      await CatalogCustomersAPI.createAddress(props.contactId, address);
    }
    useAlert(t('CATALOG.CUSTOMER.ADDRESS_SAVED'));
    dialogRef.value.close();
    emit('saved');
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

defineExpose({
  open: address => {
    form.value = address
      ? {
          ...emptyForm(),
          ...address,
          zip_code: formatZip(address.zip_code),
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
        ? t('CATALOG.CUSTOMER.EDIT_ADDRESS')
        : t('CATALOG.CUSTOMER.NEW_ADDRESS')
    "
    :confirm-button-label="t('CATALOG.COMMON.SAVE')"
    :is-loading="isSaving"
    :disable-confirm-button="!canSave"
    overflow-y-auto
    @confirm="save"
  >
    <div class="grid grid-cols-6 gap-3">
      <Input
        v-model="form.zip_code"
        class="col-span-2"
        :label="t('CATALOG.CUSTOMER.FIELDS.ZIP_CODE')"
        :message="isLookingUp ? t('CATALOG.CUSTOMER.LOOKING_UP') : ''"
        placeholder="01001-000"
        @blur="lookupZip"
        @enter="lookupZip"
      />
      <Input
        v-model="form.label"
        class="col-span-4"
        :label="t('CATALOG.CUSTOMER.FIELDS.LABEL')"
        :placeholder="t('CATALOG.CUSTOMER.FIELDS.LABEL_PLACEHOLDER')"
      />
      <Input
        v-model="form.street"
        class="col-span-4"
        :label="t('CATALOG.CUSTOMER.FIELDS.STREET')"
      />
      <Input
        v-model="form.number"
        class="col-span-2"
        :label="t('CATALOG.CUSTOMER.FIELDS.NUMBER')"
      />
      <Input
        v-model="form.complement"
        class="col-span-3"
        :label="t('CATALOG.CUSTOMER.FIELDS.COMPLEMENT')"
      />
      <Input
        v-model="form.district"
        class="col-span-3"
        :label="t('CATALOG.CUSTOMER.FIELDS.DISTRICT')"
      />
      <Input
        v-model="form.city"
        class="col-span-4"
        :label="t('CATALOG.CUSTOMER.FIELDS.CITY')"
      />
      <Input
        v-model="form.state"
        class="col-span-2"
        maxlength="2"
        :label="t('CATALOG.CUSTOMER.FIELDS.STATE')"
      />
      <Input
        v-model="form.reference"
        class="col-span-6"
        :label="t('CATALOG.CUSTOMER.FIELDS.REFERENCE')"
      />
      <label
        class="flex items-center gap-2 col-span-3 text-body-main text-n-slate-12"
      >
        <Switch v-model="form.is_default" />
        {{ t('CATALOG.CUSTOMER.FIELDS.IS_DEFAULT') }}
      </label>
      <label
        class="flex items-center gap-2 col-span-3 text-body-main text-n-slate-12"
      >
        <Switch v-model="form.is_billing" />
        {{ t('CATALOG.CUSTOMER.FIELDS.IS_BILLING') }}
      </label>
    </div>
  </Dialog>
</template>
